import 'dart:typed_data';

/// In-memory only turn record (never persisted to SQLite, per NFR-07).
class EphemeralTurn {
  const EphemeralTurn({required this.role, required this.text});

  final String role; // "learner" | "ai"
  final String text;
}

/// In-memory only state for an active session; discarded on session end (NFR-07).
class EphemeralSessionState {
  final BytesBuilder audioBuffer = BytesBuilder(copy: false);
  final List<EphemeralTurn> history = [];
  int turnsSinceLastCoaching = 99; // allow coaching on first eligible turn
  int userUtteranceCount = 0;
}

/// Manages in-memory audio buffers and transcripts for active sessions.
///
/// Ported directly from `backend/app/conversation/session_manager.py`.
class EphemeralSessionManager {
  final Map<String, EphemeralSessionState> _sessions = {};

  EphemeralSessionState getOrCreate(String sessionId) {
    return _sessions.putIfAbsent(sessionId, EphemeralSessionState.new);
  }

  void appendAudioChunk(String sessionId, Uint8List chunk) {
    getOrCreate(sessionId).audioBuffer.add(chunk);
  }

  Uint8List popAudioBuffer(String sessionId) {
    return getOrCreate(sessionId).audioBuffer.takeBytes();
  }

  void appendTurn(String sessionId, String role, String text) {
    final state = getOrCreate(sessionId);
    state.history.add(EphemeralTurn(role: role, text: text));
    if (role == 'learner' && text.trim().isNotEmpty) {
      state.userUtteranceCount += 1;
    }
  }

  int getUserUtteranceCount(String sessionId) {
    return _sessions[sessionId]?.userUtteranceCount ?? 0;
  }

  void resyncContext(String sessionId, List<EphemeralTurn> recentTurns) {
    final state = getOrCreate(sessionId);
    state.history
      ..clear()
      ..addAll(recentTurns);
  }

  void recordCoachingDelivered(String sessionId) {
    getOrCreate(sessionId).turnsSinceLastCoaching = 0;
  }

  void incrementTurnsSinceCoaching(String sessionId) {
    getOrCreate(sessionId).turnsSinceLastCoaching += 1;
  }

  void discardSession(String sessionId) {
    final state = _sessions.remove(sessionId);
    state?.audioBuffer.clear();
    state?.history.clear();
  }
}
