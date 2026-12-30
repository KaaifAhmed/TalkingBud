import 'package:uuid/uuid.dart';

import '../ai/voice_conversation_provider.dart';
import '../data/repositories/talking_bud_repository.dart';
import '../models/coaching_moment.dart';
import '../models/conversation_recap.dart';
import '../models/conversation_session_summary.dart';
import 'coaching_filter.dart';
import 'ephemeral_session_manager.dart';
import 'profile_manager.dart';

/// Result returned when starting a new local conversation session.
class StartedSession {
  const StartedSession({
    required this.summary,
    required this.greeting,
  });

  final ConversationSessionSummary summary;
  final GreetingResult greeting;
}

/// Local domain orchestrator for conversation lifecycle, coaching filtering,
/// and recap generation.
///
/// Ported from `backend/app/conversation/service.py`.
class ConversationManager {
  ConversationManager({
    required TalkingBudRepository repository,
    required ProfileManager profileManager,
    required EphemeralSessionManager ephemeralSessionManager,
    Uuid? uuid,
  }) : _repo = repository,
       _profileManager = profileManager,
       _ephemeral = ephemeralSessionManager,
       _uuid = uuid ?? const Uuid();

  final TalkingBudRepository _repo;
  final ProfileManager _profileManager;
  final EphemeralSessionManager _ephemeral;
  final Uuid _uuid;

  Future<List<ConversationSessionSummary>> listSessions(
    String learnerId,
  ) async {
    final records = await _repo.listSessions(learnerId);
    return records
        .map(
          (r) => ConversationSessionSummary(
            id: r.id,
            title: r.title,
            startedAt: r.startedAt,
            status: r.status,
          ),
        )
        .toList();
  }

  Future<StartedSession> startSession({
    required String learnerId,
    required VoiceConversationProvider provider,
  }) async {
    // End any previously active sessions first.
    final activeSessions = await _repo.listActiveSessions(learnerId);
    for (final active in activeSessions) {
      await endSession(sessionId: active.id, learnerId: learnerId);
    }

    final now = DateTime.now().toUtc();
    final session = ConversationSessionRecord(
      id: _uuid.v4(),
      learnerId: learnerId,
      startedAt: now,
      status: 'active',
    );
    await _repo.saveSession(session);

    final learnerCtx = await _profileManager.getLearnerContext(learnerId);
    final greeting = await provider.startSession(learnerCtx);

    _ephemeral.getOrCreate(session.id);
    if (greeting.text.isNotEmpty) {
      _ephemeral.appendTurn(session.id, 'ai', greeting.text);
    }

    return StartedSession(
      summary: ConversationSessionSummary(
        id: session.id,
        title: session.title,
        startedAt: session.startedAt,
        status: session.status,
      ),
      greeting: greeting,
    );
  }

  /// Evaluate a [CandidateCoaching] through the deterministic [CoachingFilter]
  /// and persist it only if it passes all gates.
  Future<CoachingMoment?> evaluateAndSaveCoaching({
    required String sessionId,
    required String learnerId,
    required CandidateCoaching candidate,
    required double? sttConfidence,
  }) async {
    final learnerCtx = await _profileManager.getLearnerContext(learnerId);
    final state = _ephemeral.getOrCreate(sessionId);

    final allowed = CoachingFilter.shouldDeliverCoaching(
      candidate: candidate,
      sttConfidence: sttConfidence,
      proficiencyLevel: learnerCtx.proficiencyLevel,
      feedbackPreference: learnerCtx.feedbackPreference,
      turnsSinceLastCoaching: state.turnsSinceLastCoaching,
    );

    if (!allowed) {
      _ephemeral.incrementTurnsSinceCoaching(sessionId);
      return null;
    }

    final record = CoachingMomentRecord(
      id: _uuid.v4(),
      sessionId: sessionId,
      feedbackArea: candidate.feedbackArea,
      guidanceType: candidate.guidanceType,
      guidanceSummary: candidate.guidanceSummary,
      originalText: candidate.originalText,
      suggestedText: candidate.suggestedText,
      learnerLevelContext: learnerCtx.proficiencyLevel,
      shownAt: DateTime.now().toUtc(),
    );
    await _repo.saveCoachingMoment(record);
    _ephemeral.recordCoachingDelivered(sessionId);

    return _toCoachingMoment(record);
  }

  Future<ConversationRecap> endSession({
    required String sessionId,
    required String learnerId,
    AiRecapSummary? aiRecap,
  }) async {
    final session = await _repo.getSession(sessionId);
    if (session == null || session.learnerId != learnerId) {
      throw StateError('Conversation session not found');
    }

    final existingRecap = await _repo.getRecapBySession(sessionId);
    if (session.status == 'completed' && existingRecap != null) {
      _ephemeral.discardSession(sessionId);
      final moments = await _repo.listCoachingMoments(sessionId);
      return _toConversationRecap(
        existingRecap,
        moments,
        session: session,
      );
    }

    final ephemeralState = _ephemeral.getOrCreate(sessionId);
    final learnerTurns = ephemeralState.history
        .where((t) => t.role == 'learner' && t.text.trim().isNotEmpty)
        .map((t) => t.text.trim())
        .toList();
    final turnCount = ephemeralState.userUtteranceCount;

    // Empty-session guard (Phase 3): discard zero-turn sessions completely.
    if (turnCount == 0 && learnerTurns.isEmpty) {
      await _repo.deleteSession(sessionId);
      _ephemeral.discardSession(sessionId);
      return ConversationRecap.empty(sessionId: sessionId);
    }

    final now = DateTime.now().toUtc();
    final durationSeconds = now.difference(session.startedAt).inSeconds.clamp(
      0,
      100000000,
    );

    // Use AI-generated title when available, otherwise derive a concise 3–5 word title.
    var title = session.title;
    if (title == null || title.isEmpty) {
      title = (aiRecap?.title != null && aiRecap!.title!.isNotEmpty)
          ? aiRecap.title!
          : _generateShortTitle(
              learnerTurns.isNotEmpty ? learnerTurns.first : null,
              session.startedAt,
            );
    }

    final updatedSession = session.copyWith(
      title: title,
      endedAt: now,
      durationSeconds: durationSeconds,
      status: 'completed',
    );
    await _repo.saveSession(updatedSession);

    final moments = await _repo.listCoachingMoments(sessionId);
    final prioritizedMoments = moments.take(5).toList();
    final improvements = prioritizedMoments
        .take(3)
        .map((m) => m.guidanceSummary)
        .toList();

    // Build real positive observation from actual session activity.
    final minutes = (durationSeconds / 60).floor();
    final durationLabel = minutes >= 1
        ? '$minutes min ${durationSeconds % 60}s'
        : '${durationSeconds}s';
    final effectiveTurns = turnCount > 0 ? turnCount : learnerTurns.length;
    final positive =
        (aiRecap?.positiveObservation != null &&
            aiRecap!.positiveObservation!.isNotEmpty)
        ? aiRecap.positiveObservation!
        : 'You completed $effectiveTurns speaking '
              '${effectiveTurns == 1 ? 'turn' : 'turns'} over $durationLabel.';

    // Determine recurring coaching area for a clear next focus.
    final areaCounts = <String, int>{};
    for (final m in moments) {
      areaCounts[m.feedbackArea] = (areaCounts[m.feedbackArea] ?? 0) + 1;
    }
    String nextFocus;
    if (aiRecap?.nextFocus != null && aiRecap!.nextFocus!.isNotEmpty) {
      nextFocus = aiRecap.nextFocus!;
    } else if (areaCounts.isNotEmpty) {
      final topArea =
          (areaCounts.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
              .first
              .key
              .replaceAll('_', ' ');
      nextFocus = 'Focus on $topArea in your next conversation.';
    } else {
      nextFocus =
          'Keep building fluency by trying a slightly longer answer next time.';
    }

    final recap = ConversationRecapRecord(
      id: _uuid.v4(),
      sessionId: sessionId,
      selectedImprovementSummaries: improvements,
      positiveObservation: positive,
      nextFocus: nextFocus,
      createdAt: now,
    );
    await _repo.saveRecap(recap);

    // Discard ephemeral audio & transcript (NFR-07).
    _ephemeral.discardSession(sessionId);

    // Notify Profile Manager to update ProgressAggregate.
    await _profileManager.updateProgress(
      learnerId: learnerId,
      durationSeconds: durationSeconds,
      coachingMoments: moments,
    );

    return _toConversationRecap(
      recap,
      prioritizedMoments,
      session: updatedSession,
      turnCount: effectiveTurns,
    );
  }

  Future<ConversationRecap> getSessionRecap({
    required String sessionId,
    required String learnerId,
  }) async {
    final session = await _repo.getSession(sessionId);
    if (session == null || session.learnerId != learnerId) {
      throw StateError('Conversation session not found');
    }
    final recap = await _repo.getRecapBySession(sessionId);
    if (recap == null) {
      throw StateError('Conversation recap not found');
    }
    final moments = await _repo.listCoachingMoments(sessionId);
    return _toConversationRecap(recap, moments, session: session);
  }

  CoachingMoment _toCoachingMoment(CoachingMomentRecord r) {
    return CoachingMoment(
      id: r.id,
      category: r.guidanceType,
      originalText: r.originalText,
      suggestedText: r.suggestedText,
      explanation: r.guidanceSummary,
      isFlagged: r.learnerFeedbackStatus == 'unhelpful_or_inaccurate',
    );
  }

  ConversationRecap _toConversationRecap(
    ConversationRecapRecord recap,
    List<CoachingMomentRecord> moments, {
    ConversationSessionRecord? session,
    int turnCount = 0,
  }) {
    return ConversationRecap(
      sessionId: recap.sessionId,
      summary: recap.positiveObservation,
      strengths: [recap.positiveObservation],
      focusAreas: [
        ...recap.selectedImprovementSummaries,
        'Next focus: ${recap.nextFocus}',
      ],
      coachingMoments: moments.map(_toCoachingMoment).toList(),
      isFlagged: recap.isFlagged,
      title: session?.title,
      date: session?.startedAt ?? recap.createdAt,
      durationSeconds: session?.durationSeconds ?? 0,
      turnCount: turnCount,
    );
  }

  String _generateShortTitle(String? firstUtterance, DateTime startedAt) {
    if (firstUtterance == null || firstUtterance.trim().isEmpty) {
      return 'Conversation (${_formatMonthDay(startedAt)})';
    }
    var cleaned = firstUtterance.trim().replaceAll(RegExp(r'[^\w\s]'), '');
    cleaned = cleaned.replaceFirst(
      RegExp(
        r'^(um|uh|so|well|hi|hello|hey|i want to talk about|let us talk about|can we talk about)\s+',
        caseSensitive: false,
      ),
      '',
    );
    final words = cleaned
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(5)
        .toList();
    if (words.isEmpty) {
      return 'Conversation (${_formatMonthDay(startedAt)})';
    }
    final titled = words
        .map((w) => '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}')
        .join(' ');
    return titled;
  }

  String _formatMonthDay(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[dt.month - 1]} ${dt.day.toString().padLeft(2, '0')}';
  }
}
