import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/companion_personas.dart';
import '../../core/navigation/app_route_observer.dart';
import '../../core/theme/app_colors.dart';
import '../widgets/talking_bud_logo.dart';
import '../../models/active_session_state.dart';
import '../../shared/widgets/companion/companion_state.dart';
import '../../shared/widgets/companion/voice_waveform.dart';
import '../../state/app_state.dart';
import '../widgets/ai_avatar_widget.dart';
import '../widgets/coaching_history.dart';
import '../widgets/coaching_overlay.dart';
import '../widgets/connection_banner.dart';
import '../widgets/conversation_drawer.dart';
import '../widgets/transcription_box.dart';
import 'recap_screen.dart';

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key});

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen>
    with RouteAware {
  static const _idleNudgeDelay = Duration(seconds: 45);

  AppState? _observedAppState;
  ModalRoute<dynamic>? _observedRoute;
  Timer? _idleNudgeTimer;
  String? _nudgeSessionId;
  bool _isRouteVisible = false;
  bool _hasNudgedDuringIdle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final appState = context.read<AppState>();
      if (appState.activeSession == null && !appState.isLoading) {
        appState.startSession().catchError((_) {});
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != _observedRoute) {
      if (_observedRoute != null) appRouteObserver.unsubscribe(this);
      _observedRoute = route;
      if (route != null) {
        appRouteObserver.subscribe(this, route);
        _isRouteVisible = route.isCurrent;
      }
    }

    final appState = context.read<AppState>();
    if (appState != _observedAppState) {
      _observedAppState?.removeListener(_updateIdleNudgeTimer);
      _observedAppState = appState;
      appState.addListener(_updateIdleNudgeTimer);
    }
    _updateIdleNudgeTimer();
  }

  @override
  void didPush() {
    _isRouteVisible = true;
    _updateIdleNudgeTimer();
  }

  @override
  void didPopNext() {
    _isRouteVisible = true;
    _updateIdleNudgeTimer();
  }

  @override
  void didPushNext() {
    _isRouteVisible = false;
    _updateIdleNudgeTimer();
  }

  @override
  void didPop() {
    _isRouteVisible = false;
    _updateIdleNudgeTimer();
  }

  void _updateIdleNudgeTimer() {
    final appState = _observedAppState;
    final session = appState?.activeSession;
    if (session?.sessionId != _nudgeSessionId) {
      _idleNudgeTimer?.cancel();
      _idleNudgeTimer = null;
      _nudgeSessionId = session?.sessionId;
      _hasNudgedDuringIdle = false;
    }

    final canNudge =
        _isRouteVisible &&
        appState != null &&
        session != null &&
        session.connectionStatus == ConnectionStatus.connected &&
        !session.isUserSpeaking &&
        !session.isAiSpeaking &&
        !appState.isLoading &&
        !appState.isStartingUserTurn &&
        !appState.isSendingAttachedAudio;
    if (!canNudge) {
      _idleNudgeTimer?.cancel();
      _idleNudgeTimer = null;
      return;
    }
    if (_hasNudgedDuringIdle || _idleNudgeTimer != null) return;

    _idleNudgeTimer = Timer(_idleNudgeDelay, () {
      _idleNudgeTimer = null;
      final currentAppState = _observedAppState;
      final currentSession = currentAppState?.activeSession;
      if (!_isRouteVisible ||
          currentAppState == null ||
          currentSession == null ||
          currentSession.sessionId != _nudgeSessionId ||
          currentSession.connectionStatus != ConnectionStatus.connected ||
          currentSession.isUserSpeaking ||
          currentSession.isAiSpeaking ||
          currentAppState.isLoading ||
          currentAppState.isStartingUserTurn ||
          currentAppState.isSendingAttachedAudio) {
        return;
      }
      _hasNudgedDuringIdle = true;
      currentAppState.nudgeUser();
    });
  }

  void _resetIdleNudgeTimerForUserAction() {
    _idleNudgeTimer?.cancel();
    _idleNudgeTimer = null;
    _hasNudgedDuringIdle = false;
  }

  Future<void> _endSession(BuildContext context) async {
    final appState = context.read<AppState>();
    try {
      await appState.endSession();
      if (!context.mounted) return;
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const RecapScreen()));
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error ending session: $e')));
    }
  }

  Future<void> _toggleMicrophone(
    BuildContext context,
    AppState appState,
    bool isUserSpeaking,
  ) async {
    try {
      if (isUserSpeaking) {
        await appState.endUserTurn();
      } else {
        await appState.startUserTurn();
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not access the microphone. Check your browser permission '
            'and use HTTPS or localhost. Details: $e',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final session = appState.activeSession;
    final microphoneDisabled =
        appState.isStartingUserTurn ||
        appState.isSendingAttachedAudio ||
        session?.isAiSpeaking == true;

    return Scaffold(
      appBar: AppBar(
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: 'Open menu',
            onPressed: () => Scaffold.of(context).openDrawer(),
            icon: const Icon(
              Icons.menu_rounded,
              color: AppColors.primary,
              size: 26,
            ),
          ),
        ),
        title: const TalkingBudLogo(),
        actions: [
          if (session != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton(
                onPressed: appState.isLoading ? null : () => _endSession(context),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: const Text(
                  'End chat',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
      drawer: const ConversationDrawer(),
      body: SafeArea(
        top: false,
        child: session == null
            ? Builder(
                builder: (context) {
                  final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? false;
                  if (!appState.isLoading &&
                      isCurrentRoute &&
                      appState.latestRecap == null &&
                      appState.errorMessage == null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted &&
                          (ModalRoute.of(context)?.isCurrent ?? false) &&
                          appState.activeSession == null &&
                          appState.latestRecap == null &&
                          appState.errorMessage == null &&
                          !appState.isLoading) {
                        appState.startSession().catchError((_) {});
                      }
                    });
                  }
                  return const Center(child: CircularProgressIndicator());
                },
              )
            : Column(
                children: [
                  if (appState.isOffline)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Card(
                        elevation: 0,
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.wifi_off_rounded,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  "You're offline. Check your connection and try again.",
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              TextButton(
                                onPressed: () => appState.retryConnection(),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (appState.isDailyLimitReached)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Card(
                        elevation: 0,
                        color: Theme.of(context).colorScheme.surfaceContainerHigh,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  "You've reached today's practice limit. Come back tomorrow!",
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              TextButton(
                                onPressed: () => appState.clearErrorMessage(),
                                child: const Text('OK'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (appState.errorMessage != null)
                    MaterialBanner(
                      content: Text(appState.errorMessage!),
                      actions: [
                        TextButton(
                          onPressed: () => appState.clearErrorMessage(),
                          child: const Text('Dismiss'),
                        ),
                      ],
                    ),
                  if (session.connectionStatus == ConnectionStatus.error)
                    ConnectionBanner(
                      onRetry: appState.retryConnection,
                      onEndAndSave: () => _endSession(context),
                    ),
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: AiAvatarWidget(
                          avatarId: appState.selectedAvatarId,
                          avatarState: session.avatarState,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Builder(
                    builder: (context) {
                      final partnerName = resolveCompanionPersona(
                        appState.selectedAvatarId,
                      ).name;
                      final statusLabel = switch (session.connectionStatus) {
                        ConnectionStatus.connecting => 'Connecting…',
                        ConnectionStatus.reconnecting => 'Reconnecting…',
                        ConnectionStatus.error => 'Connection paused',
                        ConnectionStatus.connected => switch (session.avatarState) {
                            AvatarState.idle => 'Tap mic to speak',
                            AvatarState.listening => 'Listening…',
                            AvatarState.processing => 'Thinking…',
                            AvatarState.greeting ||
                            AvatarState.speaking =>
                              '$partnerName is speaking',
                          },
                      };
                      return Text(
                        statusLabel,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: session.isUserSpeaking
                              ? AppColors.error
                              : AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<double>(
                    valueListenable: appState.audioLevel,
                    builder: (context, level, _) => VoiceWaveform(
                      audioLevel: level,
                      state: switch (session.avatarState) {
                        AvatarState.idle => ConversationState.idle,
                        AvatarState.greeting => ConversationState.speaking,
                        AvatarState.listening => ConversationState.listening,
                        AvatarState.processing => ConversationState.thinking,
                        AvatarState.speaking => ConversationState.speaking,
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                  TranscriptionBox(
                    entries: session.liveTranscript,
                    onReplay: appState.canReplayLastAiAudio
                        ? appState.replayLastAiAudio
                        : null,
                  ),
                  CoachingOverlay(
                    moment: appState.activeUnacknowledgedCoaching,
                    onAcknowledge: appState.acknowledgeCoachingMoment,
                    onFlag: (id) => appState.flagFeedback(
                      targetType: 'coaching_moment',
                      targetId: id,
                    ),
                  ),
                  Stack(
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.none,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 20, 0, 32),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CoachingHistoryButton(
                              hasUnread: appState.hasUnreadCoaching,
                              onPressed: () {
                                showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  builder: (_) => CoachingHistorySheet(
                                    moments: session.coachingMoments,
                                    onFlag: (id) => appState.flagFeedback(
                                      targetType: 'coaching_moment',
                                      targetId: id,
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Hints',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 24),
                        GestureDetector(
                          onTap: microphoneDisabled
                              ? null
                              : () {
                                  _resetIdleNudgeTimerForUserAction();
                                  _toggleMicrophone(
                                    context,
                                    appState,
                                    session.isUserSpeaking,
                                  );
                                },
                          child: CircleAvatar(
                            radius: 44,
                            backgroundColor: session.isUserSpeaking
                                ? Theme.of(context).colorScheme.error
                                : session.isAiSpeaking
                                ? AppColors.secondary.withValues(alpha: 0.7)
                                : microphoneDisabled
                                ? AppColors.primary.withValues(alpha: 0.75)
                                : Theme.of(context).colorScheme.primary,
                            child: session.connectionStatus ==
                                    ConnectionStatus.connecting
                                ? const SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 3,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(
                                    session.isUserSpeaking
                                        ? Icons.stop_rounded
                                        : session.isAiSpeaking
                                        ? Icons.graphic_eq_rounded
                                        : Icons.mic_rounded,
                                    color: session.isAiSpeaking
                                        ? AppColors.primary
                                        : Colors.white,
                                    size: 38,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 24),
                        const SizedBox(width: 64),
                      ],
                    ),
                  ),
                      Positioned(
                        top: -12,
                        child: IgnorePointer(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: appState.voiceHint == null
                                ? const SizedBox.shrink()
                                : Container(
                                    key: ValueKey(appState.voiceHint),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(999),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.08),
                                          blurRadius: 10,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: Text(
                                      appState.voiceHint!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onSurface,
                                            fontWeight: FontWeight.w500,
                                          ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  @override
  void dispose() {
    _idleNudgeTimer?.cancel();
    _observedAppState?.removeListener(_updateIdleNudgeTimer);
    appRouteObserver.unsubscribe(this);
    super.dispose();
  }
}
