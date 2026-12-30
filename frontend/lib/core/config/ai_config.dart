/// Runtime AI configuration loaded from build-time `--dart-define`.
///
/// No permanent Gemini API key is embedded in the Flutter client.
/// Live sessions fetch short-lived ephemeral tokens from the Cloudflare Worker
/// token-broker (`POST /api/token`).
class AiConfig {
  const AiConfig._();

  /// Base URL of the deployed Cloudflare Worker token-broker.
  /// Example: `https://talkingbud-token-broker.<subdomain>.workers.dev`
  static const String tokenBrokerUrl = String.fromEnvironment(
    'TOKEN_BROKER_URL',
    defaultValue: '',
  );

  /// Fallback model name if omitted by the broker response.
  static const String geminiLiveModel = String.fromEnvironment(
    'GEMINI_LIVE_MODEL',
    defaultValue: 'models/gemini-4-live',
  );

  /// Force the deterministic offline mock voice provider (useful for dev/tests).
  static const bool useMockVoiceProvider = bool.fromEnvironment(
    'USE_MOCK_VOICE_PROVIDER',
    defaultValue: false,
  );

  static bool get hasTokenBrokerUrl => tokenBrokerUrl.trim().isNotEmpty;

  static Uri tokenEndpointUri([String? baseUrl]) {
    final raw = (baseUrl ?? tokenBrokerUrl).trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$raw/api/token');
  }

  static Uri geminiLiveWebSocketUriForToken(String ephemeralToken) {
    return Uri.parse(
      'wss://generativelanguage.googleapis.com/ws/'
      'google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained'
      '?access_token=${Uri.encodeQueryComponent(ephemeralToken)}',
    );
  }
}
