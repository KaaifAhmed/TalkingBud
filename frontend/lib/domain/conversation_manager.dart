import 'package:uuid/uuid.dart';

import '../ai/voice_conversation_provider.dart';
import '../data/repositories/speech_coach_repository.dart';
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
    required SpeechCoachRepository repository,
    required ProfileManager profileManager,
    required EphemeralSessionManager ephemeralSessionManager,
    Uuid? uuid,
  }) : _repo = repository,
       _profileManager = profileManager,
       _ephemeral = ephemeralSessionManager,
       _uuid = uuid ?? const Uuid();

  final SpeechCoachRepository _repo;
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
  }) async {
    final session = await _repo.getSession(sessionId);
    if (session == null || session.learnerId != learnerId) {
      throw StateError('Conversation session not found');
    }

    final existingRecap = await _repo.getRecapBySession(sessionId);
    if (session.status == 'completed' && existingRecap != null) {
      _ephemeral.discardSession(sessionId);
      final moments = await _repo.listCoachingMoments(sessionId);
      return _toConversationRecap(existingRecap, moments);
    }

    final now = DateTime.now().toUtc();
    final durationSeconds = now.difference(session.startedAt).inSeconds.clamp(
      0,
      100000000,
    );

    // Derive a short title from in-memory learner turns before discarding (NFR-07).
    var title = session.title;
    if (title == null || title.isEmpty) {
      final ephemeralState = _ephemeral.getOrCreate(sessionId);
      final learnerTurns = ephemeralState.history
          .where((t) => t.role == 'learner' && t.text.trim().isNotEmpty)
          .map((t) => t.text.trim())
          .toList();
      if (learnerTurns.isNotEmpty) {
        final words = learnerTurns.first.split(RegExp(r'\s+'));
        final snippet = words.take(6).join(' ');
        title = words.length > 6 ? '$snippet...' : snippet;
      } else {
        title = 'Conversation (${_formatMonthDay(session.startedAt)})';
      }
    }

    final updatedSession = session.copyWith(
      title: title,
      endedAt: now,
      durationSeconds: durationSeconds,
      status: 'completed',
    );
    await _repo.saveSession(updatedSession);

    final moments = await _repo.listCoachingMoments(sessionId);
    final improvements = moments.take(3).map((m) => m.guidanceSummary).toList();
    if (improvements.isEmpty) {
      improvements.add('Keep practicing full sentences to build fluency.');
    }

    const positive = 'You stayed engaged throughout your conversation.';
    final nextFocus = moments.isNotEmpty
        ? 'Practice ${moments.first.feedbackArea.replaceAll('_', ' ')} in your next session.'
        : 'Try expressing ideas with more detail in your next session.';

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

    return _toConversationRecap(recap, moments);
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
    return _toConversationRecap(recap, moments);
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
    List<CoachingMomentRecord> moments,
  ) {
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
    );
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
