import 'coaching_moment.dart';

/// Post-session recap built from real session data (Phase 3).
class ConversationRecap {
  const ConversationRecap({
    required this.sessionId,
    required this.summary,
    required this.strengths,
    required this.focusAreas,
    required this.coachingMoments,
    this.isFlagged = false,
    this.title,
    this.date,
    this.durationSeconds = 0,
    this.turnCount = 0,
    this.isEmptySession = false,
  });

  final String sessionId;
  final String summary;
  final List<String> strengths;
  final List<String> focusAreas;
  final List<CoachingMoment> coachingMoments;
  final bool isFlagged;
  final String? title;
  final DateTime? date;
  final int durationSeconds;
  final int turnCount;
  final bool isEmptySession;

  /// Returned when the learner ends a session with zero spoken turns.
  factory ConversationRecap.empty({required String sessionId}) {
    return ConversationRecap(
      sessionId: sessionId,
      summary: "You didn't start a conversation this time.",
      strengths: const [],
      focusAreas: const [],
      coachingMoments: const [],
      isEmptySession: true,
    );
  }

  factory ConversationRecap.fromJson(Map<String, dynamic> json) {
    final positive = json['positiveObservation']?.toString() ?? '';
    final improvements =
        (json['selectedImprovementSummaries'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
    final nextFocus = json['nextFocus']?.toString() ?? '';

    return ConversationRecap(
      sessionId: json['sessionId']?.toString() ?? '',
      summary: json['summary']?.toString() ??
          (positive.isNotEmpty ? positive : 'Session completed.'),
      strengths: json['strengths'] != null
          ? (json['strengths'] as List<dynamic>)
              .map((e) => e.toString())
              .toList()
          : (positive.isNotEmpty ? [positive] : const []),
      focusAreas: json['focusAreas'] != null
          ? (json['focusAreas'] as List<dynamic>)
              .map((e) => e.toString())
              .toList()
          : [
              ...improvements,
              if (nextFocus.isNotEmpty) 'Next focus: $nextFocus',
            ],
      coachingMoments: (json['coachingMoments'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(CoachingMoment.fromJson)
          .toList(),
    );
  }

  ConversationRecap copyWith({bool? isFlagged}) {
    return ConversationRecap(
      sessionId: sessionId,
      summary: summary,
      strengths: strengths,
      focusAreas: focusAreas,
      coachingMoments: coachingMoments,
      isFlagged: isFlagged ?? this.isFlagged,
      title: title,
      date: date,
      durationSeconds: durationSeconds,
      turnCount: turnCount,
      isEmptySession: isEmptySession,
    );
  }
}
