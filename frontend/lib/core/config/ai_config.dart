/// Phase 1 temporary AI configuration loaded from build-time `--dart-define`.
///
/// Never hardcode real API keys in committed source. Phase 2 replaces the
/// temporary key with a Cloudflare Worker token-broker minting ephemeral tokens.
class AiConfig {
  const AiConfig._();

  /// Temporary dev-only Gemini API key passed via `--dart-define=GEMINI_API_KEY=...`.
  static const String geminiApiKey = String.fromEnvironment(
    'GEMINI_API_KEY',
    defaultValue: '',
  );

  /// Gemini Live model used for direct BidiGenerateContent WebSocket sessions.
  static const String geminiLiveModel = String.fromEnvironment(
    'GEMINI_LIVE_MODEL',
    defaultValue: 'models/gemini-4-live',
  );

  /// Force the deterministic offline mock voice provider (useful for dev/tests).
  static const bool useMockVoiceProvider = bool.fromEnvironment(
    'USE_MOCK_VOICE_PROVIDER',
    defaultValue: false,
  );

  static bool get hasGeminiApiKey => geminiApiKey.trim().isNotEmpty;

  static Uri geminiLiveWebSocketUri(String apiKey) {
    return Uri.parse(
      'wss://generativelanguage.googleapis.com/ws/'
      'google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent'
      '?key=${Uri.encodeQueryComponent(apiKey)}',
    );
  }
}
