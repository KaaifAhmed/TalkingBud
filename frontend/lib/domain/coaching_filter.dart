import '../ai/voice_conversation_provider.dart';

/// Deterministic Coaching Filter ported from `backend/app/conversation/coaching_filter.py`.
///
/// Enforces BR-01..BR-06, FR-12, FR-14, and FR-15 locally in app code rather
/// than relying on AI prompts.
class CoachingFilter {
  const CoachingFilter._();

  static const double minSttConfidence = 0.70;
  static const double minCoachingConfidence = 0.75;

  /// Minimum turns between coaching moments per `feedbackPreference` (FR-14).
  static const Map<String, int> preferenceTurnInterval = {
    'minimal': 3,
    'balanced': 2,
    'detailed': 1,
  };

  /// Returns `true` only if [candidate] passes uncertainty, level,
  /// and preference/frequency gates.
  static bool shouldDeliverCoaching({
    required CandidateCoaching? candidate,
    required double? sttConfidence,
    required String proficiencyLevel,
    required String feedbackPreference,
    required int turnsSinceLastCoaching,
  }) {
    if (candidate == null) return false;

    // Uncertainty Gate (FR-15, BR-05)
    if (sttConfidence == null ||
        sttConfidence < minSttConfidence ||
        candidate.confidence < minCoachingConfidence) {
      return false;
    }

    // Level Gate (FR-12): Beginners receive foundational corrections only
    if (proficiencyLevel == 'beginner' &&
        candidate.guidanceType == 'naturalness_suggestion') {
      return false;
    }

    // Preference & Frequency Gate (FR-14)
    if (feedbackPreference == 'minimal' &&
        candidate.feedbackArea != 'grammar' &&
        candidate.feedbackArea != 'communication_clarity') {
      return false;
    }

    final requiredInterval = preferenceTurnInterval[feedbackPreference] ?? 2;
    if (turnsSinceLastCoaching < requiredInterval) {
      return false;
    }

    return true;
  }
}
