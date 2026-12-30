import 'dart:typed_data';

/// Minimal learner context exposed to the AI / Conversation Layer.
class LearnerContext {
  const LearnerContext({
    required this.learnerId,
    required this.name,
    required this.proficiencyLevel,
    required this.interests,
    required this.feedbackPreference,
    this.selectedAvatarId = 'avatar_1',
  });

  final String learnerId;
  final String name;
  final String proficiencyLevel;
  final List<String> interests;
  final String feedbackPreference;
  final String selectedAvatarId;
}

/// Candidate coaching signal returned by the AI provider for filtering.
class CandidateCoaching {
  const CandidateCoaching({
    required this.feedbackArea,
    required this.guidanceType,
    required this.guidanceSummary,
    required this.confidence,
    this.originalText = '',
    this.suggestedText = '',
  });

  final String feedbackArea; // grammar | vocabulary | naturalness | communication_clarity
  final String guidanceType; // correction | naturalness_suggestion
  final String guidanceSummary;
  final double confidence;
  final String originalText;
  final String suggestedText;
}

/// Greeting returned when a new live conversation session starts.
class GreetingResult {
  const GreetingResult({required this.text, this.audioBytes});

  final String text;
  final Uint8List? audioBytes;
}

/// Result of a single turn processed by a [VoiceConversationProvider].
class TurnEvent {
  const TurnEvent({
    required this.type,
    this.text,
    this.audioBytes,
    this.pcmChunk,
    this.audioStreamComplete = false,
    this.sttConfidence,
    this.candidateCoaching,
    this.errorMessage,
  });

  /// Event types:
  /// - `user_transcript`
  /// - `ai_response`
  /// - `ai_audio_chunk`
  /// - `ai_audio_reset`
  /// - `candidate_coaching`
  /// - `error`
  /// - `disconnected`
  final String type;
  final String? text;
  final Uint8List? audioBytes;
  final Uint8List? pcmChunk;
  final bool audioStreamComplete;
  final double? sttConfidence;
  final CandidateCoaching? candidateCoaching;
  final String? errorMessage;
}

/// Structured end-of-session review returned by the AI provider.
class AiRecapSummary {
  const AiRecapSummary({
    this.title,
    this.positiveObservation,
    this.nextFocus,
  });

  final String? title;
  final String? positiveObservation;
  final String? nextFocus;
}

/// Provider-agnostic interface for live voice conversations (direct Gemini Live or mock).
abstract class VoiceConversationProvider {
  /// Broadcast stream of real-time turn events from the provider.
  Stream<TurnEvent> get events;

  /// Whether the live transport is currently connected.
  bool get isConnected;

  /// Opens a live conversation session and returns the initial AI greeting.
  Future<GreetingResult> startSession(LearnerContext learner);

  /// Re-establishes a dropped connection with optional recent turn context.
  Future<void> reconnect(
    LearnerContext learner,
    List<Map<String, String>> recentTurns,
  );

  /// Streams a raw microphone PCM audio chunk to the provider.
  void sendAudioChunk(Uint8List chunk);

  /// Signals that the learner finished speaking their current turn.
  Future<void> endUserTurn();

  /// Requests a gentle conversational nudge from the AI partner.
  Future<void> sendUserNudge();

  /// Requests a short AI-generated end-of-session recap before closing.
  /// Returns `null` if unavailable or unsupported by the provider.
  Future<AiRecapSummary?> generateRecapSummary({
    required LearnerContext learner,
    required List<Map<String, String>> recentTurns,
  }) async => null;

  /// Closes the live session and releases transport resources.
  Future<void> close();

  /// Permanently disposes stream controllers and resources.
  void dispose();
}
