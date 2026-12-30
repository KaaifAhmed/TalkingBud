import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/config/ai_config.dart';
import 'google_auth_service.dart';

/// Ephemeral token and runtime config returned by `POST /api/token`.
class EphemeralSessionToken {
  const EphemeralSessionToken({
    required this.token,
    required this.model,
    this.expireTime,
    this.config = const {},
  });

  final String token;
  final String model;
  final DateTime? expireTime;
  final Map<String, dynamic> config;
}

/// Thrown when the Worker rejects the Google ID token (`401`).
class TokenBrokerAuthException implements Exception {
  const TokenBrokerAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Thrown when the user has exceeded their daily session quota (`429`).
class TokenBrokerRateLimitException implements Exception {
  const TokenBrokerRateLimitException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Fetches short-lived Gemini Live ephemeral tokens and runtime config from
/// the Cloudflare Worker token-broker using the learner's Google ID token.
class TokenBrokerService {
  TokenBrokerService({
    required GoogleAuthService authService,
    String? baseUrl,
    http.Client? httpClient,
  }) : _auth = authService,
       _baseUrl = baseUrl ?? AiConfig.tokenBrokerUrl,
       _http = httpClient ?? http.Client();

  final GoogleAuthService _auth;
  final String _baseUrl;
  final http.Client _http;

  Future<EphemeralSessionToken> fetchSessionToken({
    bool interactive = true,
  }) async {
    if (_baseUrl.trim().isEmpty) {
      throw StateError(
        'TOKEN_BROKER_URL is not set. Run with '
        '--dart-define=TOKEN_BROKER_URL=https://<worker>.workers.dev '
        'or enable --dart-define=USE_MOCK_VOICE_PROVIDER=true.',
      );
    }

    final idToken = await _auth.getIdToken(interactive: interactive);
    if (idToken == null || idToken.isEmpty) {
      throw const TokenBrokerAuthException(
        'Please sign in with Google to start a live conversation.',
      );
    }

    final res = await _http.post(
      AiConfig.tokenEndpointUri(_baseUrl),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
    );

    Map<String, dynamic> body = const {};
    try {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      // Keep empty map if server returned non-JSON.
    }

    if (res.statusCode == 401) {
      throw TokenBrokerAuthException(
        body['error']?.toString() ??
            'Your Google sign-in expired. Please sign in again.',
      );
    }
    if (res.statusCode == 429) {
      throw TokenBrokerRateLimitException(
        body['error']?.toString() ??
            'Daily session limit reached. Please try again tomorrow.',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError(
        body['error']?.toString() ??
            'Failed to fetch session token (HTTP ${res.statusCode}).',
      );
    }

    final token = body['token']?.toString() ?? '';
    if (token.isEmpty) {
      throw StateError('Token broker response was missing "token".');
    }
    final model = body['model']?.toString().trim().isNotEmpty == true
        ? body['model'].toString().trim()
        : AiConfig.geminiLiveModel;
    final expireRaw = body['expireTime']?.toString();
    final config = body['config'] is Map<String, dynamic>
        ? body['config'] as Map<String, dynamic>
        : const <String, dynamic>{};

    return EphemeralSessionToken(
      token: token,
      model: model,
      expireTime: expireRaw != null ? DateTime.tryParse(expireRaw) : null,
      config: config,
    );
  }
}
