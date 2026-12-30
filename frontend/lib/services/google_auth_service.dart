import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' as auth;

import '../core/config/google_auth_config.dart';

/// Handles `google_sign_in` 7.x initialization and separates user
/// authentication from Google Drive `appDataFolder` authorization.
class GoogleAuthService {
  GoogleAuthService({String? serverClientId})
    : _serverClientId = serverClientId ?? GoogleAuthConfig.webClientId;

  static const List<String> driveScopes = [drive.DriveApi.driveAppdataScope];

  final String _serverClientId;
  bool _initialized = false;
  GoogleSignInAccount? _currentAccount;
  drive.DriveApi? _cachedDriveApi;

  GoogleSignInAccount? get currentAccount => _currentAccount;
  bool get isInitialized => _initialized;

  /// Must be called once during app startup before calling [authenticate].
  Future<void> initialize() async {
    if (_initialized) return;
    if (_serverClientId.trim().isEmpty) {
      debugPrint(
        'GoogleAuthService: GOOGLE_WEB_CLIENT_ID is not set. '
        'Pass --dart-define=GOOGLE_WEB_CLIENT_ID=... to enable Google Sign-In.',
      );
      return;
    }
    try {
      await GoogleSignIn.instance.initialize(
        serverClientId: _serverClientId.trim(),
      );
      _initialized = true;
    } catch (e, stack) {
      debugPrint('GoogleAuthService initialization failed: $e\n$stack');
    }
  }

  /// Ensures `GoogleSignIn.instance` is initialized before auth calls.
  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (_serverClientId.trim().isEmpty) {
      throw StateError(
        'Google Sign-In is not configured. Rebuild with '
        '--dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com',
      );
    }
    await initialize();
    if (!_initialized) {
      throw StateError('Google Sign-In failed to initialize.');
    }
  }

  /// Returns an authenticated [drive.DriveApi] scoped to `drive.appdata`.
  ///
  /// Reuses the cached [drive.DriveApi] and [GoogleSignInAccount] in memory so
  /// repeated backups never re-trigger the sign-in modal. When [interactive] is
  /// `false`, performs silent checks only and returns `null` if user
  /// interaction would be required.
  Future<drive.DriveApi?> getDriveApi({required bool interactive}) async {
    if (_cachedDriveApi != null) return _cachedDriveApi;
    if (!_initialized && !interactive) return null;
    await _ensureInitialized();

    final signIn = GoogleSignIn.instance;

    // 1. Reuse in-memory account; only try silent sign-in if null.
    GoogleSignInAccount? account = _currentAccount;
    account ??= await signIn.attemptLightweightAuthentication();
    if (account == null && interactive) {
      account = await signIn.authenticate(scopeHint: driveScopes);
    }
    _currentAccount = account;
    if (account == null) return null;

    // 2. Check existing authorization before prompting the user.
    GoogleSignInClientAuthorization? authorization = await account
        .authorizationClient
        .authorizationForScopes(driveScopes);
    if (authorization == null && interactive) {
      authorization = await account.authorizationClient.authorizeScopes(
        driveScopes,
      );
    }
    if (authorization == null) return null;

    // 3. Bridge into an AuthClient (v3 extension method) and cache it.
    final auth.AuthClient client = authorization.authClient(
      scopes: driveScopes,
    );
    _cachedDriveApi = drive.DriveApi(client);
    return _cachedDriveApi;
  }

  /// Signs in interactively and requests the `drive.appdata` scope.
  Future<GoogleSignInAccount> connectDriveInteractive() async {
    await _ensureInitialized();
    final api = await getDriveApi(interactive: true);
    if (api == null || _currentAccount == null) {
      throw StateError('Google Drive authorization was cancelled or denied.');
    }
    return _currentAccount!;
  }

  /// Attempts silent sign-in to restore account display state on startup.
  Future<GoogleSignInAccount?> trySilentSignIn() async {
    if (!_initialized) return null;
    try {
      final account =
          await GoogleSignIn.instance.attemptLightweightAuthentication();
      _currentAccount = account;
      return account;
    } catch (_) {
      return null;
    }
  }

  /// Returns a Google Sign-In ID token for authenticating against the
  /// Cloudflare Worker token-broker (`POST /api/token`).
  Future<String?> getIdToken({required bool interactive}) async {
    if (!_initialized && !interactive) return null;
    await _ensureInitialized();

    final signIn = GoogleSignIn.instance;
    GoogleSignInAccount? account = _currentAccount;
    account ??= await signIn.attemptLightweightAuthentication();
    if (account == null && interactive) {
      account = await signIn.authenticate(scopeHint: driveScopes);
    }
    _currentAccount = account;
    if (account == null) return null;

    return account.authentication.idToken;
  }

  Future<void> signOut() async {
    if (!_initialized) return;
    await GoogleSignIn.instance.signOut();
    _currentAccount = null;
    _cachedDriveApi = null;
  }
}
