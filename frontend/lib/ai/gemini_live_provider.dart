import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/config/ai_config.dart';
import '../services/token_broker_service.dart';
import 'companion_personas.dart';
import 'voice_conversation_provider.dart';

/// Direct client-to-Gemini Live WebSocket provider authenticated via
/// short-lived ephemeral tokens minted by the Cloudflare Worker token-broker.
class GeminiLiveProvider implements VoiceConversationProvider {
  GeminiLiveProvider({required this._tokenBroker});

  final TokenBrokerService _tokenBroker;
  String _model = AiConfig.geminiLiveModel;

  final StreamController<TurnEvent> _eventsController =
      StreamController<TurnEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  bool _connected = false;
  bool _activityActive = false;
  bool _paused = false;
  String? _resumptionHandle;
  LearnerContext? _learner;
  Timer? _idleTimer;
  StringBuffer _pendingAiText = StringBuffer();
  Completer<AiRecapSummary?>? _recapCompleter;

  static const Duration _idleCloseTimeout = Duration(seconds: 95);

  @override
  Stream<TurnEvent> get events => _eventsController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<GreetingResult> startSession(LearnerContext learner) async {
    await _connect(learner);

    // Ask Gemini Live to open the conversation with a live spoken greeting.
    final topic = learner.interests.isNotEmpty
        ? learner.interests.join(', ')
        : 'everyday life';
    _pendingAiText = StringBuffer();
    _sendJson({
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {
                'text':
                    'Greet ${learner.name}, an ${learner.proficiencyLevel} '
                    'English learner interested in $topic. Open a natural '
                    'conversation in one or two short, warm sentences.',
              },
            ],
          },
        ],
        'turnComplete': true,
      },
    });

    return const GreetingResult(text: '');
  }

  @override
  Future<void> reconnect(
    LearnerContext learner,
    List<Map<String, String>> recentTurns,
  ) async {
    await close();
    await _connect(learner);
    if (recentTurns.isNotEmpty) {
      final contextText = recentTurns
          .map((t) => '${t['role']}: ${t['text']}')
          .join('\n');
      _sendJson({
        'clientContent': {
          'turns': [
            {
              'role': 'user',
              'parts': [
                {
                  'text':
                      'Resume our conversation naturally. Recent context:\n$contextText',
                },
              ],
            },
          ],
          'turnComplete': false,
        },
      });
    }
  }

  Future<void> _connect(LearnerContext learner) async {
    _learner = learner;
    _paused = false;
    _cancelIdleTimer();
    await _closeSocketOnly();

    final sessionToken = await _tokenBroker.fetchSessionToken(
      interactive: true,
    );
    _model = sessionToken.model;
    final uri = AiConfig.geminiLiveWebSocketUriForToken(sessionToken.token);
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;

    try {
      await channel.ready;
    } catch (error, stackTrace) {
      _connected = false;
      debugPrint('Gemini socket connection error: $error');
      debugPrint('Gemini socket connection stack trace: $stackTrace');
      rethrow;
    }

    _connected = true;
    _sub = channel.stream.listen(
      _handleIncomingMessage,
      onError: (Object error, StackTrace stackTrace) {
        debugPrint('Gemini socket stream error: $error');
        debugPrint('Gemini socket stream stack trace: $stackTrace');
        _eventsController.add(
          TurnEvent(type: 'error', errorMessage: error.toString()),
        );
      },
      onDone: () {
        final code = _channel?.closeCode;
        final reason = _channel?.closeReason;
        _connected = false;
        _cancelIdleTimer();
        // Treat 1000 (proactive idle close) and 1008 (server inactivity close)
        // as a normal pause so the session stays intact for seamless resume.
        if (code == 1000 ||
            (code == 1008 &&
                (reason?.toLowerCase().contains('inactiv') ?? true))) {
          _paused = true;
          return;
        }
        if (code != null) {
          debugPrint(
            'Gemini socket closed unexpectedly '
            '(code: $code, reason: ${reason ?? "none"})',
          );
          _eventsController.add(
            TurnEvent(
              type: 'error',
              errorMessage:
                  'Gemini Live closed ($code): ${reason?.isNotEmpty == true ? reason : "check API key and GEMINI_LIVE_MODEL"}',
            ),
          );
        }
        _eventsController.add(const TurnEvent(type: 'disconnected'));
      },
    );

    final persona = resolveCompanionPersona(learner.selectedAvatarId);
    final systemPrompt =
        '${persona.toneInstruction} '
        'The learner is ${learner.name} (level: ${learner.proficiencyLevel}, '
        'interests: ${learner.interests.join(', ')}, '
        'feedbackPreference: ${learner.feedbackPreference}). '
        'Respond meaning-first in natural, concise spoken English. '
        'When the learner makes a clear mistake or has a high-value improvement '
        'appropriate for their level, call the report_coaching_moment tool '
        'with at most one short, polite coaching tip. Enclose the corrected part '
        'of the sentence in asterisks (e.g. "I *went* to the park."). '
        'Never report a mistake in the response, only in the report_coaching_moment tool';

    _sendJson({
      'setup': {
        'model': _model,
        'generationConfig': {
          'responseModalities': ['AUDIO'],
          'speechConfig': {
            'voiceConfig': {
              'prebuiltVoiceConfig': {'voiceName': persona.googlePersonaName},
            },
          },
        },
        'inputAudioTranscription': {},
        'outputAudioTranscription': {},
        'sessionResumption': {
          if (_resumptionHandle != null) 'handle': _resumptionHandle,
        },
        'realtimeInputConfig': {
          'automaticActivityDetection': {'disabled': true},
        },
        'tools': [
          {
            'functionDeclarations': [
              {
                'name': 'report_coaching_moment',
                'description': 'Report at most one gentle, high-value coaching moment for the learner\'s latest utterance. Do not speak the JSON aloud.',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'feedbackArea': {
                      'type': 'STRING',
                      'enum': [
                        'grammar',
                        'vocabulary',
                        'naturalness',
                        'communication_clarity',
                      ],
                    },
                    'guidanceType': {
                      'type': 'STRING',
                      'enum': ['correction', 'naturalness_suggestion'],
                    },
                    'guidanceSummary': {
                      'type': 'STRING',
                      'description': 'Brief, polite 1-sentence tip.',
                    },
                    'originalText': {
                      'type': 'STRING',
                      'description': 'What the learner said.',
                    },
                    'suggestedText': {
                      'type': 'STRING',
                      'description': 'Corrected sentence with the changed part in *asterisks*.',
                    },
                    'confidence': {
                      'type': 'NUMBER',
                      'description': 'Confidence from 0.0 to 1.0.',
                    },
                  },
                  'required': [
                    'feedbackArea',
                    'guidanceType',
                    'guidanceSummary',
                    'originalText',
                    'suggestedText',
                    'confidence',
                  ],
                },
              },
              {
                'name': 'submit_session_recap',
                'description': 'Submit a short end-of-session review with title, positiveObservation, and nextFocus.',
                'parameters': {
                  'type': 'OBJECT',
                  'properties': {
                    'title': {
                      'type': 'STRING',
                      'description': 'Concise 3-5 word conversation title.',
                    },
                    'positiveObservation': {
                      'type': 'STRING',
                      'description': 'Specific, encouraging 1-2 sentence observation of what the learner did well.',
                    },
                    'nextFocus': {
                      'type': 'STRING',
                      'description': 'One clear, actionable focus area for the next conversation.',
                    },
                  },
                  'required': ['title', 'positiveObservation', 'nextFocus'],
                },
              },
            ],
          },
        ],
        'systemInstruction': {
          'parts': [
            {'text': systemPrompt},
          ],
        },
      },
    });
  }

  @override
  void sendAudioChunk(Uint8List chunk) {
    if (chunk.isEmpty) return;
    _cancelIdleTimer();
    if (!_connected && _paused && _learner != null) {
      // Transparently resume with a fresh ephemeral token and saved handle.
      unawaited(_connect(_learner!));
      return;
    }
    if (!_connected || _channel == null) return;
    if (!_activityActive) {
      _activityActive = true;
      _sendJson({
        'realtimeInput': {'activityStart': {}},
      });
    }
    _sendJson({
      'realtimeInput': {
        'audio': {
          'mimeType': 'audio/pcm;rate=16000',
          'data': base64Encode(chunk),
        },
      },
    });
  }

  @override
  Future<void> endUserTurn() async {
    if (!_connected || _channel == null) return;
    _pendingAiText = StringBuffer();
    if (_activityActive) {
      _activityActive = false;
      _sendJson({
        'realtimeInput': {'activityEnd': {}},
      });
    }
  }

  @override
  Future<AiRecapSummary?> generateRecapSummary({
    required LearnerContext learner,
    required List<Map<String, String>> recentTurns,
  }) async {
    if (!_connected || _channel == null || recentTurns.isEmpty) return null;

    final completer = Completer<AiRecapSummary?>();
    _recapCompleter = completer;

    final summaryLines = recentTurns
        .take(20)
        .map((t) => '${t['role']}: ${t['text']}')
        .join('\n');

    _sendJson({
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {
                'text':
                    'The conversation has ended. Call the submit_session_recap tool '
                    'based on this conversation (do NOT speak aloud):\n$summaryLines',
              },
            ],
          },
        ],
        'turnComplete': true,
      },
    });

    try {
      return await completer.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => null,
      );
    } finally {
      if (_recapCompleter == completer) {
        _recapCompleter = null;
      }
    }
  }

  @override
  Future<void> sendUserNudge() async {
    if (!_connected || _channel == null) return;
    _pendingAiText = StringBuffer();
    _sendJson({
      'clientContent': {
        'turns': [
          {
            'role': 'user',
            'parts': [
              {
                'text': 'Give me a short, friendly prompt to keep our conversation going.',
              },
            ],
          },
        ],
        'turnComplete': true,
      },
    });
  }

  void _handleIncomingMessage(dynamic raw) {
    if (raw is! String && raw is! List<int>) {
      debugPrint(
        'Gemini socket received unsupported message type: ${raw.runtimeType}',
      );
      return;
    }
    String text;
    try {
      text = raw is String ? raw : utf8.decode(raw);
    } catch (error, stackTrace) {
      debugPrint('Gemini socket returned invalid text data: $error');
      debugPrint('Gemini socket text decode stack trace: $stackTrace');
      return;
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } catch (error, stackTrace) {
      debugPrint('Gemini socket returned invalid JSON: $error');
      debugPrint('Gemini socket invalid JSON payload: $text');
      debugPrint('Gemini socket JSON decode stack trace: $stackTrace');
      return;
    }

    final errorPayload = json['error'];
    if (errorPayload != null) {
      final errorText = errorPayload is Map<String, dynamic>
          ? jsonEncode(errorPayload)
          : errorPayload.toString();
      debugPrint('Gemini socket returned error: $errorText');
      _eventsController.add(TurnEvent(type: 'error', errorMessage: errorText));
      return;
    }

    // Save latest resumable sessionResumption handle in memory.
    final resumptionUpdate =
        json['sessionResumptionUpdate'] as Map<String, dynamic>?;
    if (resumptionUpdate != null && resumptionUpdate['resumable'] == true) {
      final newHandle = resumptionUpdate['newHandle']?.toString();
      if (newHandle != null && newHandle.isNotEmpty) {
        _resumptionHandle = newHandle;
      }
    }

    // Handle in-band coaching tool calls from the same Gemini Live session.
    final toolCall = json['toolCall'] as Map<String, dynamic>?;
    if (toolCall != null) {
      final functionCalls =
          toolCall['functionCalls'] as List<dynamic>? ?? const [];
      final responses = <Map<String, dynamic>>[];
      for (final call in functionCalls.whereType<Map<String, dynamic>>()) {
        final name = call['name']?.toString();
        final id = call['id']?.toString();
        final args = call['args'] as Map<String, dynamic>? ?? const {};
        if (name == 'report_coaching_moment' &&
            args['feedbackArea'] != null &&
            args['guidanceType'] != null &&
            args['guidanceSummary'] != null) {
          _eventsController.add(
            TurnEvent(
              type: 'candidate_coaching',
              // Documented synthetic proxy for Gemini Live transcripts
              // (see docs/contracts/conversation.md).
              sttConfidence: 0.70,
              candidateCoaching: CandidateCoaching(
                feedbackArea: args['feedbackArea'].toString(),
                guidanceType: args['guidanceType'].toString(),
                guidanceSummary: args['guidanceSummary'].toString(),
                originalText: args['originalText']?.toString() ?? '',
                suggestedText: args['suggestedText']?.toString() ?? '',
                confidence: (args['confidence'] as num?)?.toDouble() ?? 0.0,
              ),
            ),
          );
        } else if (name == 'submit_session_recap') {
          final recapCompleter = _recapCompleter;
          if (recapCompleter != null && !recapCompleter.isCompleted) {
            recapCompleter.complete(
              AiRecapSummary(
                title: args['title']?.toString().trim(),
                positiveObservation: args['positiveObservation']
                    ?.toString()
                    .trim(),
                nextFocus: args['nextFocus']?.toString().trim(),
              ),
            );
          }
        }
        if (id != null && name != null) {
          responses.add({
            'id': id,
            'name': name,
            'response': {
              'result': 'recorded',
              if (name == 'report_coaching_moment')
                'instruction':
                    'Do not repeat or rephrase your previous spoken response.',
            },
            if (name == 'report_coaching_moment') 'scheduling': 'SILENT',
          });
        }
      }
      if (responses.isNotEmpty) {
        _sendJson({
          'toolResponse': {'functionResponses': responses},
        });
      }
    }

    final serverContent = json['serverContent'] as Map<String, dynamic>?;
    if (serverContent == null) return;

    final inputTranscription =
        serverContent['inputTranscription'] as Map<String, dynamic>?;
    final inputText = inputTranscription?['text']?.toString().trim();
    if (inputText != null && inputText.isNotEmpty) {
      _eventsController.add(
        TurnEvent(type: 'user_transcript', text: inputText),
      );
    }

    final outputTranscription =
        serverContent['outputTranscription'] as Map<String, dynamic>?;
    final outputText = outputTranscription?['text']?.toString();
    if (outputText != null && outputText.isNotEmpty) {
      _pendingAiText.write(outputText);
    }

    final modelTurn = serverContent['modelTurn'] as Map<String, dynamic>?;
    final parts = modelTurn?['parts'] as List<dynamic>? ?? const [];
    for (final part in parts.whereType<Map<String, dynamic>>()) {
      final partText = part['text']?.toString();
      if (partText != null && partText.isNotEmpty) {
        _pendingAiText.write(partText);
      }

      final inlineData = part['inlineData'] as Map<String, dynamic>?;
      final dataB64 = inlineData?['data']?.toString();
      if (dataB64 != null && dataB64.isNotEmpty) {
        final pcmChunk = base64Decode(dataB64);
        _eventsController.add(
          TurnEvent(type: 'ai_audio_chunk', pcmChunk: pcmChunk),
        );
      }
    }

    if (serverContent['turnComplete'] == true) {
      final replyText = _pendingAiText.toString().trim();
      _pendingAiText = StringBuffer();
      _eventsController.add(
        TurnEvent(
          type: 'ai_response',
          text: replyText,
          audioStreamComplete: true,
        ),
      );
      _startIdleTimer();
    }
  }

  void _startIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleCloseTimeout, () {
      if (!_connected || _activityActive) return;
      _paused = true;
      unawaited(_closeSocketOnly(normalClosure: true));
    });
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  Future<void> _closeSocketOnly({bool normalClosure = false}) async {
    _connected = false;
    _activityActive = false;
    _cancelIdleTimer();
    final sub = _sub;
    _sub = null;
    final channel = _channel;
    _channel = null;
    await sub?.cancel();
    try {
      await channel?.sink.close(normalClosure ? 1000 : null);
    } catch (error, stackTrace) {
      debugPrint('Gemini socket close error: $error');
      debugPrint('Gemini socket close stack trace: $stackTrace');
    }
  }

  void _sendJson(Map<String, dynamic> payload) {
    try {
      _channel?.sink.add(jsonEncode(payload));
    } catch (error, stackTrace) {
      debugPrint('Gemini socket send error: $error');
      debugPrint('Gemini socket send stack trace: $stackTrace');
      _eventsController.add(
        TurnEvent(type: 'error', errorMessage: error.toString()),
      );
    }
  }

  @override
  Future<void> close() async {
    _paused = false;
    _resumptionHandle = null;
    await _closeSocketOnly(normalClosure: true);
  }

  @override
  void dispose() {
    unawaited(close());
    _eventsController.close();
  }
}
