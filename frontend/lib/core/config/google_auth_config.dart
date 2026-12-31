/// Google OAuth configuration passed via build-time `--dart-define`.
///
/// Example:
/// ```bash
/// flutter run \
///   --dart-define=TOKEN_BROKER_URL=https://<worker>.workers.dev \
///   --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com
/// ```
class GoogleAuthConfig {
  const GoogleAuthConfig._();

  /// Web OAuth 2.0 client ID used as `serverClientId` for `GoogleSignIn.instance.initialize`.
  static const String webClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  static bool get hasWebClientId => webClientId.trim().isNotEmpty;
}
