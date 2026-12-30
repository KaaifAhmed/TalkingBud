import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'ai/gemini_live_provider.dart';
import 'ai/mock_voice_provider.dart';
import 'core/config/ai_config.dart';
import 'core/navigation/app_route_observer.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/sqlite_talking_bud_repository.dart';
import 'services/drive_sync_adapter.dart';
import 'services/google_auth_service.dart';
import 'services/token_broker_service.dart';
import 'state/app_state.dart';
import 'ui/screens/conversation_screen.dart';
import 'ui/screens/onboarding_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final googleAuthService = GoogleAuthService();
  await googleAuthService.initialize();
  final driveSyncAdapter = DriveSyncAdapter(authService: googleAuthService);
  final tokenBrokerService = TokenBrokerService(authService: googleAuthService);
  final repository = SqliteTalkingBudRepository();
  final voiceProvider =
      AiConfig.useMockVoiceProvider || !AiConfig.hasTokenBrokerUrl
          ? MockVoiceProvider()
          : GeminiLiveProvider(tokenBroker: tokenBrokerService);

  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState(
        repository: repository,
        voiceProvider: voiceProvider,
        googleAuthService: googleAuthService,
        driveSyncAdapter: driveSyncAdapter,
      ),
      child: const TalkingBudApp(),
    ),
  );
}

class TalkingBudApp extends StatelessWidget {
  const TalkingBudApp({super.key});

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
