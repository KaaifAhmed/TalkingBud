import 'package:flutter_test/flutter_test.dart';
import 'package:talking_bud/ai/mock_voice_provider.dart';
import 'package:talking_bud/ai/voice_conversation_provider.dart';
import 'package:talking_bud/data/repositories/in_memory_talking_bud_repository.dart';
import 'package:talking_bud/domain/coaching_filter.dart';
import 'package:talking_bud/domain/conversation_manager.dart';
import 'package:talking_bud/domain/ephemeral_session_manager.dart';
import 'package:talking_bud/domain/profile_manager.dart';

void main() {
  group('CoachingFilter', () {
    const grammarCandidate = CandidateCoaching(
      feedbackArea: 'grammar',
      guidanceType: 'correction',
      guidanceSummary: 'Use past tense "went".',
      confidence: 0.9,
    );

    const naturalnessCandidate = CandidateCoaching(
      feedbackArea: 'naturalness',
      guidanceType: 'naturalness_suggestion',
      guidanceSummary: 'Say "grab a coffee" instead.',
      confidence: 0.9,
    );

    test('blocks coaching when STT or candidate confidence is too low', () {
      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: grammarCandidate,
          sttConfidence: 0.65,
          proficiencyLevel: 'intermediate',
          feedbackPreference: 'balanced',
          turnsSinceLastCoaching: 5,
        ),
        isFalse,
      );

      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: const CandidateCoaching(
            feedbackArea: 'grammar',
            guidanceType: 'correction',
            guidanceSummary: 'Low confidence.',
            confidence: 0.60,
          ),
          sttConfidence: 0.95,
          proficiencyLevel: 'intermediate',
          feedbackPreference: 'balanced',
          turnsSinceLastCoaching: 5,
        ),
        isFalse,
      );
    });

    test('blocks naturalness suggestions for beginners', () {
      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: naturalnessCandidate,
          sttConfidence: 0.95,
          proficiencyLevel: 'beginner',
          feedbackPreference: 'detailed',
          turnsSinceLastCoaching: 10,
        ),
        isFalse,
      );
    });

    test('enforces minimal preference area filter and turn intervals', () {
      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: naturalnessCandidate,
          sttConfidence: 0.95,
          proficiencyLevel: 'intermediate',
          feedbackPreference: 'minimal',
          turnsSinceLastCoaching: 10,
        ),
        isFalse,
      );

      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: grammarCandidate,
          sttConfidence: 0.95,
          proficiencyLevel: 'intermediate',
          feedbackPreference: 'minimal',
          turnsSinceLastCoaching: 2,
        ),
        isFalse,
      );

      expect(
        CoachingFilter.shouldDeliverCoaching(
          candidate: grammarCandidate,
          sttConfidence: 0.95,
          proficiencyLevel: 'intermediate',
          feedbackPreference: 'minimal',
          turnsSinceLastCoaching: 3,
        ),
        isTrue,
      );
    });
  });

  group('Local Profile & Conversation Lifecycle', () {
    late InMemoryTalkingBudRepository repo;
    late ProfileManager profileManager;
    late EphemeralSessionManager ephemeral;
    late ConversationManager conversationManager;
    late MockVoiceProvider provider;

    setUp(() {
      repo = InMemoryTalkingBudRepository();
      profileManager = ProfileManager(repository: repo);
      ephemeral = EphemeralSessionManager();
      conversationManager = ConversationManager(
        repository: repo,
        profileManager: profileManager,
        ephemeralSessionManager: ephemeral,
      );
      provider = MockVoiceProvider();
    });

    tearDown(() {
      provider.dispose();
    });

    test('creates learner, runs session with coaching, generates recap, updates dashboard', () async {
      final learner = await profileManager.createLearner(
        name: 'Ayesha',
        nativeLanguage: 'Urdu',
        proficiencyLevel: 'intermediate',
        interests: const ['travel', 'books'],
        feedbackPreference: 'balanced',
      );

      final initialDashboard = await profileManager.getDashboard(learner.id);
      expect(initialDashboard.totalSessions, 0);

      final started = await conversationManager.startSession(
        learnerId: learner.id,
        provider: provider,
      );
      expect(started.greeting.text, contains('Ayesha'));
      expect(started.summary.status, 'active');

      // Record an ephemeral learner turn for title derivation.
      ephemeral.appendTurn(
        started.summary.id,
        'learner',
        'I want to talk about my trip to Lahore.',
      );

      // Deliver a valid coaching moment.
      final moment = await conversationManager.evaluateAndSaveCoaching(
        sessionId: started.summary.id,
        learnerId: learner.id,
        sttConfidence: 0.92,
        candidate: const CandidateCoaching(
          feedbackArea: 'grammar',
          guidanceType: 'correction',
          guidanceSummary: 'Use past tense "went".',
          originalText: 'I go there yesterday',
          suggestedText: 'I went there yesterday',
          confidence: 0.9,
        ),
      );
      expect(moment, isNotNull);

      // Flag the coaching moment.
      await profileManager.recordFeedbackFlag(
        learnerId: learner.id,
        targetType: 'coaching_moment',
        targetId: moment!.id,
      );

      // End session & verify recap + progress + ephemeral discard.
      final recap = await conversationManager.endSession(
        sessionId: started.summary.id,
        learnerId: learner.id,
      );
      expect(recap.sessionId, started.summary.id);
      expect(recap.focusAreas, contains('Use past tense "went".'));
      expect(recap.coachingMoments.single.isFlagged, isTrue);

      final updatedDashboard = await profileManager.getDashboard(learner.id);
      expect(updatedDashboard.totalSessions, 1);
      expect(updatedDashboard.recurringPatternSummary, contains('grammar'));

      // Verify session title was derived cleanly and status is completed.
      final sessions = await conversationManager.listSessions(learner.id);
      expect(sessions.single.status, 'completed');
      expect(sessions.single.title, equals('My Trip To Lahore'));

      // Verify ephemeral state was cleared.
      expect(ephemeral.getOrCreate(started.summary.id).history, isEmpty);
    });

    test('discards zero-turn empty sessions without saving or updating progress', () async {
      final learner = await profileManager.createLearner(
        name: 'Ayesha',
        nativeLanguage: 'Urdu',
        proficiencyLevel: 'intermediate',
        interests: const ['travel'],
        feedbackPreference: 'balanced',
      );

      final started = await conversationManager.startSession(
        learnerId: learner.id,
        provider: provider,
      );

      final recap = await conversationManager.endSession(
        sessionId: started.summary.id,
        learnerId: learner.id,
      );

      expect(recap.isEmptySession, isTrue);
      expect(await conversationManager.listSessions(learner.id), isEmpty);
      final dashboard = await profileManager.getDashboard(learner.id);
      expect(dashboard.totalSessions, 0);
    });
  });
}
