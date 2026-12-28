import 'package:uuid/uuid.dart';

import '../ai/voice_conversation_provider.dart';
import '../data/repositories/speech_coach_repository.dart';
import '../models/learner_profile.dart';
import '../models/progress_dashboard.dart';

/// Local domain manager for Learner profiles, dashboard progress, and feedback flags.
///
/// Ported from `backend/app/profile/service.py`.
class ProfileManager {
  ProfileManager({
    required SpeechCoachRepository repository,
    Uuid? uuid,
  }) : _repo = repository,
       _uuid = uuid ?? const Uuid();

  final SpeechCoachRepository _repo;
  final Uuid _uuid;

  Future<LearnerProfile?> getCurrentProfile() async {
    final record = await _repo.getFirstLearner();
    return record != null ? _toLearnerProfile(record) : null;
  }

  Future<LearnerProfile> createLearner({
    required String name,
    required String nativeLanguage,
    required String proficiencyLevel,
    required List<String> interests,
    String feedbackPreference = 'balanced',
    String selectedAvatarId = 'avatar_1',
  }) async {
    final now = DateTime.now().toUtc();
    final learner = LearnerRecord(
      id: _uuid.v4(),
      name: name.trim(),
      nativeLanguage: nativeLanguage.trim(),
      targetLanguage: 'en',
      proficiencyLevel: proficiencyLevel,
      interests: interests,
      feedbackPreference: feedbackPreference,
      selectedAvatarId: selectedAvatarId,
      createdAt: now,
    );
    await _repo.saveLearner(learner);

    final progress = ProgressAggregateRecord(
      learnerId: learner.id,
      activityMeasures: const {
        'totalSessions': 0,
        'totalMinutes': 0,
        'sessionsThisWeek': 0,
        'minutesThisWeek': 0,
      },
      recurringPatternSummary: const [],
      strengthSummary: 'Ready to start your first speaking session!',
      suggestedFocus: 'Talk about anything you enjoy and speak naturally.',
      updatedAt: now,
    );
    await _repo.saveProgress(progress);
    return _toLearnerProfile(learner);
  }

  Future<LearnerProfile> updateProfile(
    String learnerId,
    Map<String, dynamic> updates,
  ) async {
    final existing = await _repo.getLearner(learnerId);
    if (existing == null) {
      throw StateError('Learner profile not found');
    }
    final updated = existing.copyWith(
      name: updates['name']?.toString(),
      proficiencyLevel: updates['proficiencyLevel']?.toString(),
      interests: updates['interests'] is List
          ? (updates['interests'] as List).map((e) => e.toString()).toList()
          : null,
      feedbackPreference: updates['feedbackPreference']?.toString(),
      selectedAvatarId: updates['selectedAvatarId']?.toString(),
    );
    await _repo.saveLearner(updated);
    return _toLearnerProfile(updated);
  }

  Future<ProgressDashboard> getDashboard(String learnerId) async {
    var progress = await _repo.getProgress(learnerId);
    if (progress == null) {
      final now = DateTime.now().toUtc();
      progress = ProgressAggregateRecord(
        learnerId: learnerId,
        activityMeasures: const {
          'totalSessions': 0,
          'totalMinutes': 0,
          'sessionsThisWeek': 0,
          'minutesThisWeek': 0,
        },
        recurringPatternSummary: const [],
        strengthSummary: 'Ready to start your first speaking session!',
        suggestedFocus: 'Talk about anything you enjoy and speak naturally.',
        updatedAt: now,
      );
      await _repo.saveProgress(progress);
    }
    return ProgressDashboard.fromJson({
      'progress': {
        'learnerId': progress.learnerId,
        'activityMeasures': progress.activityMeasures,
        'recurringPatternSummary': progress.recurringPatternSummary,
        'strengthSummary': progress.strengthSummary,
        'suggestedFocus': progress.suggestedFocus,
        'updatedAt': progress.updatedAt.toIso8601String(),
      },
    });
  }

  Future<LearnerContext> getLearnerContext(String learnerId) async {
    final learner = await _repo.getLearner(learnerId);
    if (learner != null) {
      return LearnerContext(
        learnerId: learner.id,
        name: learner.name,
        proficiencyLevel: learner.proficiencyLevel,
        interests: List<String>.from(learner.interests),
        feedbackPreference: learner.feedbackPreference,
        selectedAvatarId: learner.selectedAvatarId,
      );
    }
    return LearnerContext(
      learnerId: learnerId,
      name: 'Learner',
      proficiencyLevel: 'intermediate',
      interests: const ['travel', 'technology', 'daily life'],
      feedbackPreference: 'balanced',
    );
  }

  Future<void> recordFeedbackFlag({
    required String learnerId,
    required String targetType,
    required String targetId,
  }) async {
    if (targetType == 'coaching_moment') {
      final moment = await _repo.getCoachingMoment(targetId);
      if (moment == null) {
        throw StateError('Coaching moment not found');
      }
      final session = await _repo.getSession(moment.sessionId);
      if (session == null || session.learnerId != learnerId) {
        throw StateError('Coaching moment not found');
      }
      await _repo.saveCoachingMoment(
        moment.copyWith(learnerFeedbackStatus: 'unhelpful_or_inaccurate'),
      );
      return;
    }

    final recap = await _repo.getRecapBySession(targetId);
    if (recap == null) {
      throw StateError('Conversation recap not found');
    }
    final session = await _repo.getSession(recap.sessionId);
    if (session == null || session.learnerId != learnerId) {
      throw StateError('Conversation recap not found');
    }
    await _repo.saveRecap(recap.copyWith(isFlagged: true));
  }

  /// Update ProgressAggregate on session completion (FR-22).
  Future<void> updateProgress({
    required String learnerId,
    required int durationSeconds,
    required List<CoachingMomentRecord> coachingMoments,
  }) async {
    final existing = await _repo.getProgress(learnerId);
    if (existing == null) return;

    final measures = Map<String, int>.from(existing.activityMeasures);
    final addedMinutes = durationSeconds > 0
        ? (durationSeconds / 60).round().clamp(1, 1000000)
        : 0;
    final totalSessions = (measures['totalSessions'] ?? 0) + 1;
    final totalMinutes = (measures['totalMinutes'] ?? 0) + addedMinutes;
    measures['totalSessions'] = totalSessions;
    measures['totalMinutes'] = totalMinutes;
    measures['sessionsThisWeek'] = (measures['sessionsThisWeek'] ?? 0) + 1;
    measures['minutesThisWeek'] =
        (measures['minutesThisWeek'] ?? 0) + addedMinutes;

    final areaCounts = <String, int>{};
    for (final item in existing.recurringPatternSummary) {
      final area = item['feedbackArea']?.toString();
      final count = (item['count'] as num?)?.toInt();
      if (area != null && count != null) {
        areaCounts[area] = count;
      }
    }
    for (final m in coachingMoments) {
      areaCounts[m.feedbackArea] = (areaCounts[m.feedbackArea] ?? 0) + 1;
    }

    final sortedEntries = areaCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final patternSummary = sortedEntries
        .map(
          (e) => <String, dynamic>{
            'feedbackArea': e.key,
            'count': e.value,
            'trendContext': '${e.value} moments across $totalMinutes min spoken',
          },
        )
        .toList();

    final suggestedFocus = patternSummary.isNotEmpty
        ? 'Continue practicing ${(patternSummary.first['feedbackArea'] as String).replaceAll('_', ' ')}.'
        : existing.suggestedFocus;

    await _repo.saveProgress(
      ProgressAggregateRecord(
        learnerId: learnerId,
        activityMeasures: measures,
        recurringPatternSummary: patternSummary,
        strengthSummary:
            'Completed $totalSessions session(s) ($totalMinutes min spoken).',
        suggestedFocus: suggestedFocus,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> clearAllData() => _repo.deleteAllData();

  LearnerProfile _toLearnerProfile(LearnerRecord record) {
    return LearnerProfile(
      id: record.id,
      name: record.name,
      nativeLanguage: record.nativeLanguage,
      targetLanguage: record.targetLanguage,
      proficiencyLevel: record.proficiencyLevel,
      interests: record.interests,
      feedbackPreference: record.feedbackPreference,
      selectedAvatarId: record.selectedAvatarId,
    );
  }
}
