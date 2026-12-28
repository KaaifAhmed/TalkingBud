import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/config/ai_config.dart';
import 'companion_personas.dart';
import 'voice_conversation_provider.dart';

/// Direct client-to-Gemini Live WebSocket provider (Phase 1, temporary dev key).
///
/// Connects directly to the Gemini Live `v1beta` `BidiGenerateContent` endpoint
/// with no backend server or audio proxy in between. Phase 2 will supply a
/// short-lived ephemeral token minted by the Cloudflare Worker instead of a key.
class GeminiLiveProvider implements VoiceConversationProvider {
  GeminiLiveProvider({
    String? apiKey,
    String? model,
  }) : _apiKey = apiKey ?? AiConfig.geminiApiKey,
       _model = model ?? AiConfig.geminiLiveModel;

  final String _apiKey;
  final String _model;

  final StreamController<TurnEvent> _eventsController =
      StreamController<TurnEvent>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  bool _connected = false;
  bool _activityActive = false;
  StringBuffer _pendingAiText = StringBuffer();

  @override
  Stream<TurnEvent> get events => _eventsController.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<GreetingResult> startSession(LearnerContext learner) async {
    if (_apiKey.trim().isEmpty) {
      throw StateError(
        'GEMINI_API_KEY is not set. Run with --dart-define=GEMINI_API_KEY=... '
        'or enable --dart-define=USE_MOCK_VOICE_PROVIDER=true.',
      );
    }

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
    final uri = AiConfig.geminiLiveWebSocketUri(_apiKey);
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;

    try {
      await channel.ready;
    } catch (e) {
      _connected = false;
      rethrow;
    }

    _connected = true;
    _sub = channel.stream.listen(
      _handleIncomingMessage,
      onError: (Object error) {
        _eventsController.add(
          TurnEvent(type: 'error', errorMessage: error.toString()),
        );
      },
      onDone: () {
        final code = _channel?.closeCode;
        final reason = _channel?.closeReason;
        _connected = false;
        if (code != null && code != 1000) {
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
        'realtimeInputConfig': {
          'automaticActivityDetection': {'disabled': true},
        },
        'tools': [
          {
            'functionDeclarations': [
              {
                'name': 'report_coaching_moment',
                'description':
                    'Report at most one gentle, high-value coaching moment for the learner\'s latest utterance. Do not speak the JSON aloud.',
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
                      'description':
                          'Corrected sentence with the changed part in *asterisks*.',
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
    if (!_connected || _channel == null || chunk.isEmpty) return;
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
                'text':
                    'Give me a short, friendly prompt to keep our conversation going.',
              },
            ],
          },
        ],
        'turnComplete': true,
      },
    });
  }

  void _handleIncomingMessage(dynamic raw) {
    if (raw is! String && raw is! List<int>) return;
    final text = raw is String ? raw : utf8.decode(raw);
    Map<String, dynamic> json;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return;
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
        }
        if (id != null && name != null) {
          responses.add({
            'id': id,
            'name': name,
            'response': {'result': 'recorded'},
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
    }
  }

  void _sendJson(Map<String, dynamic> payload) {
    _channel?.sink.add(jsonEncode(payload));
  }

  @override
  Future<void> close() async {
    _connected = false;
    _activityActive = false;
    await _sub?.cancel();
    _sub = null;
    await _channel?.sink.close();
    _channel = null;
  }

  @override
  void dispose() {
    unawaited(close());
    _eventsController.close();
  }
}
