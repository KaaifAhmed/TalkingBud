/// Stored row representation of a Learner entity.
class LearnerRecord {
  const LearnerRecord({
    required this.id,
    required this.name,
    required this.nativeLanguage,
    this.targetLanguage = 'en',
    required this.proficiencyLevel,
    required this.interests,
    required this.feedbackPreference,
    this.selectedAvatarId = 'avatar_1',
    required this.createdAt,
  });

  final String id;
  final String name;
  final String nativeLanguage;
  final String targetLanguage;
  final String proficiencyLevel;
  final List<String> interests;
  final String feedbackPreference;
  final String selectedAvatarId;
  final DateTime createdAt;

  LearnerRecord copyWith({
    String? name,
    String? proficiencyLevel,
    List<String>? interests,
    String? feedbackPreference,
    String? selectedAvatarId,
  }) {
    return LearnerRecord(
      id: id,
      name: name ?? this.name,
      nativeLanguage: nativeLanguage,
      targetLanguage: targetLanguage,
      proficiencyLevel: proficiencyLevel ?? this.proficiencyLevel,
      interests: interests ?? this.interests,
      feedbackPreference: feedbackPreference ?? this.feedbackPreference,
      selectedAvatarId: selectedAvatarId ?? this.selectedAvatarId,
      createdAt: createdAt,
    );
  }
}

/// Stored row representation of a ProgressAggregate entity.
class ProgressAggregateRecord {
  const ProgressAggregateRecord({
    required this.learnerId,
    required this.activityMeasures,
    required this.recurringPatternSummary,
    required this.strengthSummary,
    required this.suggestedFocus,
    required this.updatedAt,
  });

  final String learnerId;
  final Map<String, int> activityMeasures;
  final List<Map<String, dynamic>> recurringPatternSummary;
  final String strengthSummary;
  final String suggestedFocus;
  final DateTime updatedAt;
}

/// Stored row representation of a ConversationSession entity.
class ConversationSessionRecord {
  const ConversationSessionRecord({
    required this.id,
    required this.learnerId,
    this.title,
    required this.startedAt,
    this.endedAt,
    this.durationSeconds = 0,
    required this.status,
  });

  final String id;
  final String learnerId;
  final String? title;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int durationSeconds;
  final String status;

  ConversationSessionRecord copyWith({
    String? title,
    DateTime? endedAt,
    int? durationSeconds,
    String? status,
  }) {
    return ConversationSessionRecord(
      id: id,
      learnerId: learnerId,
      title: title ?? this.title,
      startedAt: startedAt,
      endedAt: endedAt ?? this.endedAt,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      status: status ?? this.status,
    );
  }
}

/// Stored row representation of a CoachingMoment entity.
class CoachingMomentRecord {
  const CoachingMomentRecord({
    required this.id,
    required this.sessionId,
    required this.feedbackArea,
    required this.guidanceType,
    required this.guidanceSummary,
    this.originalText = '',
    this.suggestedText = '',
    required this.learnerLevelContext,
    required this.shownAt,
    this.learnerFeedbackStatus = 'none',
  });

  final String id;
  final String sessionId;
  final String feedbackArea;
  final String guidanceType;
  final String guidanceSummary;
  final String originalText;
  final String suggestedText;
  final String learnerLevelContext;
  final DateTime shownAt;
  final String learnerFeedbackStatus;

  CoachingMomentRecord copyWith({String? learnerFeedbackStatus}) {
    return CoachingMomentRecord(
      id: id,
      sessionId: sessionId,
      feedbackArea: feedbackArea,
      guidanceType: guidanceType,
      guidanceSummary: guidanceSummary,
      originalText: originalText,
      suggestedText: suggestedText,
      learnerLevelContext: learnerLevelContext,
      shownAt: shownAt,
      learnerFeedbackStatus:
          learnerFeedbackStatus ?? this.learnerFeedbackStatus,
    );
  }
}

/// Stored row representation of a ConversationRecap entity.
class ConversationRecapRecord {
  const ConversationRecapRecord({
    required this.id,
    required this.sessionId,
    required this.selectedImprovementSummaries,
    required this.positiveObservation,
    required this.nextFocus,
    this.isFlagged = false,
    required this.createdAt,
  });

  final String id;
  final String sessionId;
  final List<String> selectedImprovementSummaries;
  final String positiveObservation;
  final String nextFocus;
  final bool isFlagged;
  final DateTime createdAt;

  ConversationRecapRecord copyWith({bool? isFlagged}) {
    return ConversationRecapRecord(
      id: id,
      sessionId: sessionId,
      selectedImprovementSummaries: selectedImprovementSummaries,
      positiveObservation: positiveObservation,
      nextFocus: nextFocus,
      isFlagged: isFlagged ?? this.isFlagged,
      createdAt: createdAt,
    );
  }
}

/// Abstraction over local persistence for the 5 derived TalkingBud entities.
abstract class TalkingBudRepository {
  Future<LearnerRecord?> getFirstLearner();
  Future<LearnerRecord?> getLearner(String learnerId);
  Future<void> saveLearner(LearnerRecord learner);
  Future<void> deleteAllData();

  Future<ProgressAggregateRecord?> getProgress(String learnerId);
  Future<void> saveProgress(ProgressAggregateRecord progress);

  Future<List<ConversationSessionRecord>> listSessions(String learnerId);
  Future<List<ConversationSessionRecord>> listActiveSessions(String learnerId);
  Future<ConversationSessionRecord?> getSession(String sessionId);
  Future<void> saveSession(ConversationSessionRecord session);
  Future<void> deleteSession(String sessionId);

  Future<List<CoachingMomentRecord>> listCoachingMoments(String sessionId);
  Future<CoachingMomentRecord?> getCoachingMoment(String momentId);
  Future<void> saveCoachingMoment(CoachingMomentRecord moment);

  Future<ConversationRecapRecord?> getRecapBySession(String sessionId);
  Future<void> saveRecap(ConversationRecapRecord recap);
}
