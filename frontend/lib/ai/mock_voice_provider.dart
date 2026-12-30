import 'dart:async';
import 'dart:typed_data';

import 'voice_conversation_provider.dart';

/// Deterministic offline mock implementation of [VoiceConversationProvider].
///
/// Used by unit/widget tests and local development without any API key or network.
class MockVoiceProvider implements VoiceConversationProvider {
  final StreamController<TurnEvent> _eventsController =
      StreamController<TurnEvent>.broadcast();

  bool _connected = false;
  int _turnCount = 0;

  @override
  Stream<TurnEvent> get events => _eventsController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<GreetingResult> startSession(LearnerContext learner) async {
    _connected = true;
    _turnCount = 0;
    final topic = learner.interests.isNotEmpty
        ? learner.interests.first
        : 'your day';
    return GreetingResult(
      text: 'Hi ${learner.name}! Let us chat about $topic. How is it going?',
    );
  }

  @override
  Future<void> reconnect(
    LearnerContext learner,
    List<Map<String, String>> recentTurns,
  ) async {
    _connected = true;
  }

  @override
  void sendAudioChunk(Uint8List chunk) {
    // No-op in deterministic mock mode.
  }

  @override
  Future<void> endUserTurn() async {
    if (!_connected) {
      throw StateError('MockVoiceProvider is not connected.');
    }
    _turnCount += 1;

    _eventsController.add(
      TurnEvent(
        type: 'user_transcript',
        text: 'Mock learner turn $_turnCount: Yesterday I go to the park.',
        sttConfidence: 0.92,
      ),
    );

    _eventsController.add(
      TurnEvent(
        type: 'ai_response',
        text:
            'That sounds relaxing! What did you enjoy most while you were at the park?',
        audioStreamComplete: true,
        sttConfidence: 0.92,
      ),
    );

    _eventsController.add(
      const TurnEvent(
        type: 'candidate_coaching',
        sttConfidence: 0.92,
        candidateCoaching: CandidateCoaching(
          feedbackArea: 'grammar',
          guidanceType: 'correction',
          guidanceSummary: 'Use past tense "went" when talking about yesterday.',
          originalText: 'Yesterday I go to the park.',
          suggestedText: 'Yesterday I went to the park.',
          confidence: 0.90,
        ),
      ),
    );
  }

  @override
  Future<void> sendUserNudge() async {
    if (!_connected) return;
    _eventsController.add(
      const TurnEvent(
        type: 'ai_response',
        text: 'Take your time! What is one fun thing you did recently?',
        audioStreamComplete: true,
      ),
    );
  }

  @override
  Future<AiRecapSummary?> generateRecapSummary({
    required LearnerContext learner,
    required List<Map<String, String>> recentTurns,
  }) async {
    if (recentTurns.isEmpty) return null;
    return const AiRecapSummary(
      title: 'Park Visit Practice',
      positiveObservation:
          'You answered naturally and kept the conversation moving forward.',
      nextFocus: 'Practice using past-tense verbs consistently.',
    );
  }

  @override
  Future<void> close() async {
    _connected = false;
  }

  @override
  void dispose() {
    _connected = false;
    _eventsController.close();
  }
}
