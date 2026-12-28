import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ai/gemini_live_provider.dart';
import 'ai/mock_voice_provider.dart';
import 'core/config/ai_config.dart';
import 'core/navigation/app_route_observer.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/sqlite_speech_coach_repository.dart';
import 'state/app_state.dart';
import 'ui/screens/conversation_screen.dart';
import 'ui/screens/onboarding_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final repository = SqliteSpeechCoachRepository();
  final voiceProvider =
      AiConfig.useMockVoiceProvider || !AiConfig.hasGeminiApiKey
          ? MockVoiceProvider()
          : GeminiLiveProvider();

  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState(
        repository: repository,
        voiceProvider: voiceProvider,
      ),
      child: const SpeechCoachApp(),
    ),
  );
}

class SpeechCoachApp extends StatelessWidget {
  const SpeechCoachApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TalkingBud',
      theme: AppTheme.lightTheme,
      navigatorObservers: [appRouteObserver],
      home: const _LaunchGate(),
    );
  }
}

class _LaunchGate extends StatefulWidget {
  const _LaunchGate();

  @override
  State<_LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends State<_LaunchGate> {
  late final Future<bool> _restoreFuture;

  @override
  void initState() {
    super.initState();
    _restoreFuture = context.read<AppState>().tryRestoreSession();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _restoreFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return (snapshot.data ?? false)
            ? const ConversationScreen()
            : const OnboardingScreen();
      },
    );
  }
}
