import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../ai/mock_voice_provider.dart';
import '../ai/voice_conversation_provider.dart';
import '../data/repositories/in_memory_talking_bud_repository.dart';
import '../data/repositories/talking_bud_repository.dart';
import '../domain/conversation_manager.dart';
import '../domain/ephemeral_session_manager.dart';
import '../domain/profile_manager.dart';
import '../models/active_session_state.dart';
import '../models/coaching_moment.dart';
import '../models/conversation_recap.dart';
import '../models/conversation_session_summary.dart';
import '../models/learner_profile.dart';
import '../models/progress_dashboard.dart';
import '../services/audio_service.dart';
import '../services/drive_sync_adapter.dart';
import '../services/google_auth_service.dart';

/// Root application state wired exclusively to the local Domain/Logic Layer
/// and provider-agnostic [VoiceConversationProvider] (Phase 1 local-first).
class AppState extends ChangeNotifier {
  AppState({
    TalkingBudRepository? repository,
    VoiceConversationProvider? voiceProvider,
    AudioService? audioService,
    GoogleAuthService? googleAuthService,
    DriveSyncAdapter? driveSyncAdapter,
  }) : _repo = repository ?? InMemoryTalkingBudRepository(),
       _voiceProvider = voiceProvider ?? MockVoiceProvider(),
       _audio = audioService ?? AudioService(),
       _googleAuth = googleAuthService ?? GoogleAuthService(),
       _driveSync = driveSyncAdapter,
       _ephemeral = EphemeralSessionManager() {
    _profileManager = ProfileManager(repository: _repo);
    _conversationManager = ConversationManager(
      repository: _repo,
      profileManager: _profileManager,
      ephemeralSessionManager: _ephemeral,
    );
    _voiceSub = _voiceProvider.events.listen(_handleVoiceEvent);
  }

  final TalkingBudRepository _repo;
  final VoiceConversationProvider _voiceProvider;
  final AudioService _audio;
  final GoogleAuthService _googleAuth;
  final DriveSyncAdapter? _driveSync;
  final EphemeralSessionManager _ephemeral;
  late final ProfileManager _profileManager;
  late final ConversationManager _conversationManager;

  StreamSubscription<TurnEvent>? _voiceSub;
  final BytesBuilder _streamedAiAudio = BytesBuilder(copy: false);
  final List<Future<void>> _pendingCoachingSaves = [];
  bool _hasActiveAiTranscript = false;

  // Google Drive backup state
  bool isSyncingDrive = false;
  bool driveBackupEnabled = false;
  DateTime? lastBackupAt;
  String? driveErrorMessage;
  String? driveStatusMessage;

  String? get googleAccountEmail => _googleAuth.currentAccount?.email;
  String? get googleAccountDisplayName =>
      _googleAuth.currentAccount?.displayName;
  bool get isDriveConnected => _googleAuth.currentAccount != null;

  LearnerProfile? learner;
  ProgressDashboard? dashboard;
  List<ConversationSessionSummary> sessions = [];
  String? sessionsErrorMessage;
  ActiveSessionState? activeSession;
  ConversationRecap? latestRecap;
  bool isLoading = false;
  bool isStartingUserTurn = false;
  bool isSendingAttachedAudio = false;
  String? errorMessage;
  Uint8List? _lastAiAudioBytes;

  bool get canReplayLastAiAudio =>
      _lastAiAudioBytes != null &&
      _lastAiAudioBytes!.isNotEmpty &&
      !(activeSession?.isUserSpeaking ?? false);

  Future<void> replayLastAiAudio() async {
    final bytes = _lastAiAudioBytes;
    final session = activeSession;
    if (bytes == null || bytes.isEmpty || session == null) return;
    activeSession = session.copyWith(
      isAiSpeaking: true,
      avatarState: AvatarState.speaking,
    );
    notifyListeners();
    try {
      await _audio.playBytes(bytes);
    } finally {
      if (activeSession != null) {
        activeSession = activeSession!.copyWith(
          isAiSpeaking: false,
          avatarState: AvatarState.idle,
        );
        notifyListeners();
      }
    }
  }

  String get selectedAvatarId => learner?.selectedAvatarId ?? 'avatar_1';
  ValueListenable<double> get audioLevel => _audio.audioLevel;

  CoachingMoment? get activeUnacknowledgedCoaching {
    final moments = activeSession?.coachingMoments;
    if (moments == null) return null;
    for (var i = moments.length - 1; i >= 0; i--) {
      if (!moments[i].isAcknowledged) return moments[i];
    }
    return null;
  }

  bool get hasUnreadCoaching =>
      activeSession?.coachingMoments.any((m) => !m.isAcknowledged) ?? false;

  void acknowledgeCoachingMoment(String id) {
    final session = activeSession;
    if (session == null) return;
    activeSession = session.copyWith(
      coachingMoments: session.coachingMoments
          .map((m) => m.id == id ? m.copyWith(isAcknowledged: true) : m)
          .toList(),
    );
    notifyListeners();
  }

  Future<bool> tryRestoreSession() async {
    try {
      await _loadDriveMetadata();
      final existing = await _profileManager.getCurrentProfile();
      if (existing == null) return false;
      learner = existing;
      await fetchDashboard();
      await fetchSessions();
      return true;
    } catch (e, stack) {
      debugPrint('Failed to restore session: $e\n$stack');
      errorMessage = 'Could not restore your saved profile: $e';
      return learner != null;
    }
  }

  Future<void> _loadDriveMetadata() async {
    final driveSync = _driveSync;
    if (driveSync == null) return;
    driveBackupEnabled = await driveSync.isBackupEnabled();
    lastBackupAt = await driveSync.getLastBackupAt();
    await _googleAuth.trySilentSignIn();
  }

  /// Interactively signs in with Google and grants `drive.appdata` scope.
  Future<void> connectDriveBackup() async {
    final driveSync = _driveSync;
    if (driveSync == null) {
      throw StateError('Drive backup is not available in this configuration.');
    }
    isSyncingDrive = true;
    driveErrorMessage = null;
    driveStatusMessage = null;
    notifyListeners();
    try {
      final account = await _googleAuth.connectDriveInteractive();
      await driveSync.setBackupEnabled(true);
      driveBackupEnabled = true;
      lastBackupAt = await driveSync.getLastBackupAt();
      driveStatusMessage = 'Connected as ${account.email}';
    } catch (e) {
      driveErrorMessage = e.toString();
      rethrow;
    } finally {
      isSyncingDrive = false;
      notifyListeners();
    }
  }

  /// Signs in with Google, checks `appDataFolder` for an existing backup, and
  /// automatically restores it if found.
  ///
  /// Returns `true` if a previous profile/backup was restored, or `false` if
  /// no backup exists (in which case the learner can complete onboarding).
  Future<bool> signInAndCheckRestore() async {
    final driveSync = _driveSync;
    if (driveSync == null) {
      throw StateError('Drive backup is not available in this configuration.');
    }
    isSyncingDrive = true;
    driveErrorMessage = null;
    driveStatusMessage = 'Checking for your TalkingBud backup...';
    notifyListeners();
    try {
      await _googleAuth.connectDriveInteractive();
      await driveSync.setBackupEnabled(true);
      driveBackupEnabled = true;

      final remote = await driveSync.checkRemoteBackup(interactive: false);
      if (remote == null) {
        driveStatusMessage = null;
        return false;
      }

      driveStatusMessage = 'Restoring your TalkingBud backup...';
      notifyListeners();

      final manifest = await driveSync.restoreFromDrive(interactive: false);
      lastBackupAt = manifest.exportedAt;
      await fetchProfile();
      await fetchDashboard();
      await fetchSessions();
      driveStatusMessage = 'Welcome back! Backup restored.';
      return learner != null;
    } catch (e) {
      driveErrorMessage = e.toString();
      driveStatusMessage = null;
      rethrow;
    } finally {
      isSyncingDrive = false;
      notifyListeners();
    }
  }

  /// Triggers an immediate backup to Google Drive `appDataFolder`.
  Future<BackupManifest?> backupNow() async {
    final driveSync = _driveSync;
    if (driveSync == null) {
      throw StateError('Drive backup is not available in this configuration.');
    }
    isSyncingDrive = true;
    driveErrorMessage = null;
    driveStatusMessage = null;
    notifyListeners();
    try {
      final manifest = await driveSync.backupNow(interactive: true);
      if (manifest != null) {
        lastBackupAt = manifest.exportedAt;
        driveBackupEnabled = true;
        driveStatusMessage = 'Backup complete.';
      }
      return manifest;
    } catch (e) {
      driveErrorMessage = e.toString();
      rethrow;
    } finally {
      isSyncingDrive = false;
      notifyListeners();
    }
  }

  /// Checks metadata for an existing remote backup without downloading the DB.
  Future<RemoteBackupInfo?> checkRemoteBackup() async {
    final driveSync = _driveSync;
    if (driveSync == null) {
      throw StateError('Drive backup is not available in this configuration.');
    }
    isSyncingDrive = true;
    driveErrorMessage = null;
    driveStatusMessage = null;
    notifyListeners();
    try {
      return await driveSync.checkRemoteBackup(interactive: true);
    } catch (e) {
      driveErrorMessage = e.toString();
      rethrow;
    } finally {
      isSyncingDrive = false;
      notifyListeners();
    }
  }

  /// Restores the database from Google Drive and reloads profile/dashboard/sessions.
  Future<BackupManifest> restoreFromDrive() async {
    final driveSync = _driveSync;
    if (driveSync == null) {
      throw StateError('Drive backup is not available in this configuration.');
    }
    isSyncingDrive = true;
    driveErrorMessage = null;
    driveStatusMessage = null;
    notifyListeners();
    try {
      final manifest = await driveSync.restoreFromDrive(interactive: true);
      lastBackupAt = manifest.exportedAt;
      driveBackupEnabled = true;
      await fetchProfile();
      await fetchDashboard();
      await fetchSessions();
      driveStatusMessage = 'Restore complete.';
      return manifest;
    } catch (e) {
      driveErrorMessage = e.toString();
      rethrow;
    } finally {
      isSyncingDrive = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    await _audio.stopRecording();
    await _voiceProvider.close();
    if (activeSession != null) {
      _ephemeral.discardSession(activeSession!.sessionId);
    }
    await _profileManager.clearAllData();

    learner = null;
    dashboard = null;
    sessions = [];
    sessionsErrorMessage = null;
    activeSession = null;
    latestRecap = null;
    _streamedAiAudio.clear();
    errorMessage = null;
    isStartingUserTurn = false;
    isSendingAttachedAudio = false;
    notifyListeners();
  }

  Future<void> createProfile({
    required String name,
    required String nativeLanguage,
    required String proficiencyLevel,
    required List<String> interests,
    required String feedbackPreference,
    String selectedAvatarId = 'avatar_1',
  }) async {
    _setLoading(true);
    try {
      learner = await _profileManager.createLearner(
        name: name,
        nativeLanguage: nativeLanguage,
        proficiencyLevel: proficiencyLevel,
        interests: interests,
        feedbackPreference: feedbackPreference,
        selectedAvatarId: selectedAvatarId,
      );
      errorMessage = null;
      await fetchDashboard();
      await fetchSessions();
    } catch (e) {
      errorMessage = e.toString();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> fetchProfile() async {
    final current = learner;
    if (current != null) {
      final updated = await _profileManager.getCurrentProfile();
      if (updated != null) {
        learner = updated;
      }
    } else {
      learner = await _profileManager.getCurrentProfile();
    }
    notifyListeners();
  }

  Future<void> updateProfile(Map<String, dynamic> updates) async {
    final current = learner;
    if (current == null) {
      throw StateError('No learner profile loaded.');
    }
    _setLoading(true);
    try {
      learner = await _profileManager.updateProfile(current.id, updates);
      errorMessage = null;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> fetchDashboard() async {
    final current = learner;
    if (current == null) return;
    dashboard = await _profileManager.getDashboard(current.id);
    notifyListeners();
  }

  Future<void> fetchSessions() async {
    final current = learner;
    if (current == null) return;
    try {
      sessions = await _conversationManager.listSessions(current.id);
      sessionsErrorMessage = null;
    } catch (e) {
      sessionsErrorMessage = 'Could not load previous conversations: $e';
    }
    notifyListeners();
  }

  Future<ConversationRecap> fetchSessionRecap(String sessionId) async {
    final current = learner;
    if (current == null) {
      throw StateError('No learner profile loaded.');
    }
    _setLoading(true);
    try {
      final recap = await _conversationManager.getSessionRecap(
        sessionId: sessionId,
        learnerId: current.id,
      );
      latestRecap = recap;
      return recap;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> startSession() async {
    final current = learner;
    if (current == null) {
      throw StateError('Create a profile before starting a conversation.');
    }
    _setLoading(true);
    try {
      _streamedAiAudio.clear();
      final started = await _conversationManager.startSession(
        learnerId: current.id,
        provider: _voiceProvider,
      );

      final sessionSummary = started.summary;
      sessions = [
        sessionSummary,
        ...sessions
            .where((s) => s.id != sessionSummary.id)
            .map(
              (s) => s.status == 'active' ? s.copyWith(status: 'completed') : s,
            ),
      ];
      sessionsErrorMessage = null;

      final greetingText = started.greeting.text;
      final greetingAudio = started.greeting.audioBytes;
      final hasGreetingAudio = greetingAudio != null && greetingAudio.isNotEmpty;

      activeSession = ActiveSessionState(
        sessionId: sessionSummary.id,
        topicOrScenario: 'Open conversation',
        avatarState: hasGreetingAudio ? AvatarState.greeting : AvatarState.idle,
        connectionStatus: ConnectionStatus.connected,
        isAiSpeaking: hasGreetingAudio,
        liveTranscript: greetingText.isNotEmpty
            ? [TranscriptEntry(role: 'ai', text: greetingText)]
            : const [],
        turnHistory: greetingText.isNotEmpty
            ? [
                {'role': 'ai', 'text': greetingText},
              ]
            : const [],
        lastAiReply: greetingText.isNotEmpty ? greetingText : null,
      );
      latestRecap = null;
      errorMessage = null;
      notifyListeners();

      if (hasGreetingAudio) {
        unawaited(_playAiAudio(greetingAudio, sessionSummary.id));
      }
    } catch (e) {
      _setConnectionError();
      errorMessage = e.toString();
      rethrow;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> retryConnection() async {
    final session = activeSession;
    final current = learner;
    if (session == null || current == null) return;
    activeSession = session.copyWith(
      connectionStatus: ConnectionStatus.reconnecting,
    );
    notifyListeners();
    try {
      final ctx = await _profileManager.getLearnerContext(current.id);
      await _voiceProvider.reconnect(ctx, session.turnHistory);
      activeSession = activeSession?.copyWith(
        connectionStatus: ConnectionStatus.connected,
      );
      notifyListeners();
    } catch (_) {
      _setConnectionError();
    }
  }

  Future<void> startUserTurn() async {
    final session = activeSession;
    if (session == null ||
        isStartingUserTurn ||
        isSendingAttachedAudio ||
        session.isUserSpeaking ||
        session.isAiSpeaking) {
      return;
    }
    isStartingUserTurn = true;
    errorMessage = null;
    notifyListeners();
    try {
      await _audio.startRecording((chunk) {
        _ephemeral.appendAudioChunk(session.sessionId, chunk);
        _voiceProvider.sendAudioChunk(chunk);
      });
      if (activeSession?.sessionId == session.sessionId) {
        activeSession = activeSession?.copyWith(
          isUserSpeaking: true,
          avatarState: AvatarState.listening,
        );
      } else {
        await _audio.stopRecording();
      }
    } catch (e) {
      if (activeSession?.sessionId == session.sessionId) {
        activeSession = activeSession?.copyWith(
          avatarState: AvatarState.idle,
          isUserSpeaking: false,
        );
      }
      errorMessage = 'Could not start microphone recording: $e';
      rethrow;
    } finally {
      isStartingUserTurn = false;
      notifyListeners();
    }
  }

  void nudgeUser() {
    final session = activeSession;
    if (session == null ||
        session.connectionStatus != ConnectionStatus.connected ||
        session.isUserSpeaking ||
        session.isAiSpeaking ||
        isStartingUserTurn ||
        isSendingAttachedAudio ||
        !_voiceProvider.isConnected) {
      return;
    }
    activeSession = session.copyWith(
      isAiSpeaking: true,
      avatarState: AvatarState.processing,
    );
    notifyListeners();
    unawaited(
      _voiceProvider.sendUserNudge().catchError((Object e) {
        activeSession = activeSession?.copyWith(
          isAiSpeaking: false,
          avatarState: AvatarState.idle,
        );
        errorMessage = 'Could not request a conversation nudge: $e';
        notifyListeners();
      }),
    );
  }

  Future<void> endUserTurn() async {
    final session = activeSession;
    if (session == null || !session.isUserSpeaking) return;
    await _audio.stopRecording();
    final currentSession = activeSession;
    if (currentSession?.sessionId != session.sessionId) return;
    // Flush queued coaching moments once user finishes speaking (FR-07, BR-03).
    activeSession = currentSession!.copyWith(
      isUserSpeaking: false,
      isAiSpeaking: true,
      avatarState: AvatarState.processing,
      coachingMoments: [
        ...currentSession.coachingMoments,
        ...currentSession.queuedCoachingMoments,
      ],
      queuedCoachingMoments: const [],
    );
    notifyListeners();
    try {
      await _voiceProvider.endUserTurn();
    } catch (e) {
      if (activeSession?.sessionId == session.sessionId) {
        activeSession = activeSession?.copyWith(
          isAiSpeaking: false,
          avatarState: AvatarState.idle,
        );
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> sendAttachedAudio(Uint8List bytes) async {
    final session = activeSession;
    if (session == null) {
      throw StateError('No active session.');
    }
    if (session.isUserSpeaking ||
        session.isAiSpeaking ||
        isStartingUserTurn ||
        isSendingAttachedAudio) {
      throw StateError('Finish the current turn before attaching audio.');
    }
    if (!_voiceProvider.isConnected) {
      throw StateError('Connect to the conversation before attaching audio.');
    }
    if (bytes.isEmpty) {
      throw ArgumentError.value(bytes, 'bytes', 'Audio file is empty.');
    }

    isSendingAttachedAudio = true;
    activeSession = session.copyWith(
      isAiSpeaking: true,
      avatarState: AvatarState.processing,
    );
    errorMessage = null;
    notifyListeners();
    try {
      const chunkSize = 64 * 1024;
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        final end = offset + chunkSize < bytes.length
            ? offset + chunkSize
            : bytes.length;
        _voiceProvider.sendAudioChunk(
          Uint8List.sublistView(bytes, offset, end),
        );
      }
      await _voiceProvider.endUserTurn();
    } catch (e) {
      if (activeSession?.sessionId == session.sessionId) {
        activeSession = activeSession?.copyWith(
          isAiSpeaking: false,
          avatarState: AvatarState.idle,
        );
      }
      errorMessage = 'Could not send attached audio: $e';
      rethrow;
    } finally {
      isSendingAttachedAudio = false;
      notifyListeners();
    }
  }

  Future<ConversationRecap> endSession() async {
    final session = activeSession;
    final current = learner;
    if (session == null || current == null) {
      throw StateError('No active session.');
    }
    _setLoading(true);
    try {
      await _audio.stopRecording();
      // Generate AI end-of-session review while the Live session is still open.
      AiRecapSummary? aiRecap;
      if (_ephemeral.getUserUtteranceCount(session.sessionId) > 0 &&
          _voiceProvider.isConnected) {
        final ctx = await _profileManager.getLearnerContext(current.id);
        aiRecap = await _voiceProvider.generateRecapSummary(
          learner: ctx,
          recentTurns: session.turnHistory,
        );
      }
      await _voiceProvider.close();
      // Ensure any in-flight coaching moment writes finish before building recap.
      if (_pendingCoachingSaves.isNotEmpty) {
        await Future.wait(List<Future<void>>.from(_pendingCoachingSaves));
      }
      final recap = await _conversationManager.endSession(
        sessionId: session.sessionId,
        learnerId: current.id,
        aiRecap: aiRecap,
      );
      latestRecap = recap;
      activeSession = null;
      await fetchDashboard();
      await fetchSessions();
      // Non-blocking debounced background backup only for non-empty sessions.
      if (!recap.isEmptySession) {
        _driveSync?.schedulePostSessionBackup(
          onCompleted: () async {
            lastBackupAt = await _driveSync.getLastBackupAt();
            driveStatusMessage = 'Backed up automatically.';
            notifyListeners();
          },
          onError: (e) {
            driveErrorMessage = 'Auto-backup failed: $e';
            notifyListeners();
          },
        );
      }
      return recap;
    } finally {
      _setLoading(false);
    }
  }

  Future<void> flagFeedback({
    required String targetType, // "coaching_moment" | "recap"
    required String targetId,
    String reason = 'Not helpful / Inaccurate',
  }) async {
    final current = learner;
    if (current == null) return;
    await _profileManager.recordFeedbackFlag(
      learnerId: current.id,
      targetType: targetType,
      targetId: targetId,
    );
    if (targetType == 'recap' && latestRecap?.sessionId == targetId) {
      latestRecap = latestRecap?.copyWith(isFlagged: true);
    } else if (targetType == 'coaching_moment') {
      if (activeSession != null) {
        activeSession = activeSession!.copyWith(
          coachingMoments: activeSession!.coachingMoments
              .map((m) => m.id == targetId ? m.copyWith(isFlagged: true) : m)
              .toList(),
        );
      }
      if (latestRecap != null) {
        latestRecap = ConversationRecap(
          sessionId: latestRecap!.sessionId,
          summary: latestRecap!.summary,
          strengths: latestRecap!.strengths,
          focusAreas: latestRecap!.focusAreas,
          isFlagged: latestRecap!.isFlagged,
          coachingMoments: latestRecap!.coachingMoments
              .map((m) => m.id == targetId ? m.copyWith(isFlagged: true) : m)
              .toList(),
        );
      }
    }
    notifyListeners();
  }

  void _handleVoiceEvent(TurnEvent event) {
    final session = activeSession;
    final current = learner;
    if (session == null || current == null) return;

    switch (event.type) {
      case 'user_transcript':
        final transcriptText = event.text ?? '';
        if (transcriptText.isEmpty) return;
        _ephemeral.appendTurn(session.sessionId, 'learner', transcriptText);
        activeSession = session.copyWith(
          liveTranscript: [
            ...session.liveTranscript,
            TranscriptEntry(role: 'learner', text: transcriptText),
          ],
          turnHistory: [
            ...session.turnHistory,
            {'role': 'learner', 'text': transcriptText},
          ],
        );
        notifyListeners();
        break;
      case 'ai_transcript_chunk':
        final chunkText = event.text ?? '';
        if (chunkText.isEmpty) return;
        final updatedTranscript = [...session.liveTranscript];
        if (_hasActiveAiTranscript &&
            updatedTranscript.isNotEmpty &&
            updatedTranscript.last.role == 'ai') {
          final previous = updatedTranscript.removeLast();
          updatedTranscript.add(
            TranscriptEntry(role: 'ai', text: '${previous.text}$chunkText'),
          );
        } else {
          updatedTranscript.add(TranscriptEntry(role: 'ai', text: chunkText));
          _hasActiveAiTranscript = true;
        }
        activeSession = session.copyWith(liveTranscript: updatedTranscript);
        notifyListeners();
        break;
      case 'ai_response':
        final replyText = event.text ?? '';
        final streamedPcm = event.audioStreamComplete
            ? _streamedAiAudio.takeBytes()
            : Uint8List(0);
        final audioBytes = event.audioBytes ?? Uint8List(0);
        final updatedHistory = [...session.turnHistory];
        final updatedTranscript = [...session.liveTranscript];
        if (replyText.isNotEmpty) {
          _ephemeral.appendTurn(session.sessionId, 'ai', replyText);
          updatedHistory.add({'role': 'ai', 'text': replyText});
          if (_hasActiveAiTranscript &&
              updatedTranscript.isNotEmpty &&
              updatedTranscript.last.role == 'ai') {
            updatedTranscript[updatedTranscript.length - 1] =
                TranscriptEntry(role: 'ai', text: replyText);
          } else {
            updatedTranscript.add(TranscriptEntry(role: 'ai', text: replyText));
          }
        }
        _hasActiveAiTranscript = false;
        if (audioBytes.isNotEmpty) {
          _lastAiAudioBytes = audioBytes;
        } else if (streamedPcm.isNotEmpty) {
          _lastAiAudioBytes = _audio.wavFromPcm16Mono(streamedPcm);
        }
        final hasAiAudio = audioBytes.isNotEmpty || streamedPcm.isNotEmpty;
        activeSession = session.copyWith(
          lastAiReply: replyText,
          turnHistory: updatedHistory,
          liveTranscript: updatedTranscript,
          isAiSpeaking: hasAiAudio,
          avatarState: hasAiAudio
              ? AvatarState.speaking
              : AvatarState.idle,
        );
        if (hasAiAudio) {
          errorMessage = null;
        }
        notifyListeners();
        if (audioBytes.isNotEmpty) {
          unawaited(_playAiAudio(audioBytes, session.sessionId));
        } else if (event.audioStreamComplete) {
          // Audio was already streamed live via ai_audio_chunk; just finish it.
          unawaited(_finishAiAudioStream(session.sessionId));
        }
        break;
      case 'ai_audio_chunk':
        final chunk = event.pcmChunk;
        if (chunk == null || chunk.isEmpty) return;
        _streamedAiAudio.add(chunk);
        unawaited(
          _audio.appendLivePcmChunk(
            chunk,
            onPlaybackStarted: () {
              if (activeSession?.sessionId != session.sessionId) return;
              activeSession = activeSession?.copyWith(
                isAiSpeaking: true,
                avatarState: AvatarState.speaking,
              );
              notifyListeners();
            },
          ),
        );
        activeSession = session.copyWith(
          isAiSpeaking: true,
          avatarState: AvatarState.speaking,
        );
        notifyListeners();
        break;
      case 'ai_audio_reset':
        _streamedAiAudio.clear();
        _audio.resetLivePcmStream();
        unawaited(_audio.stopPlayback());
        activeSession = session.copyWith(
          isAiSpeaking: true,
          avatarState: AvatarState.processing,
        );
        notifyListeners();
        break;
      case 'candidate_coaching':
        final candidate = event.candidateCoaching;
        if (candidate == null) return;
        late final Future<void> saveFuture;
        saveFuture = _evaluateCandidateCoaching(
          sessionId: session.sessionId,
          learnerId: current.id,
          candidate: candidate,
          sttConfidence: event.sttConfidence,
        ).whenComplete(() => _pendingCoachingSaves.remove(saveFuture));
        _pendingCoachingSaves.add(saveFuture);
        break;
      case 'error':
        errorMessage = event.errorMessage ?? 'Voice provider error';
        activeSession = session.copyWith(
          isAiSpeaking: false,
          avatarState: AvatarState.idle,
        );
        notifyListeners();
        break;
      case 'disconnected':
        if (activeSession != null) {
          activeSession = activeSession!.copyWith(
            isAiSpeaking: false,
            avatarState: AvatarState.idle,
          );
          _setConnectionError();
        }
        break;
    }
  }

  Future<void> _evaluateCandidateCoaching({
    required String sessionId,
    required String learnerId,
    required CandidateCoaching candidate,
    required double? sttConfidence,
  }) async {
    final moment = await _conversationManager.evaluateAndSaveCoaching(
      sessionId: sessionId,
      learnerId: learnerId,
      candidate: candidate,
      sttConfidence: sttConfidence,
    );
    if (moment == null) return;
    final currentSession = activeSession;
    if (currentSession == null || currentSession.sessionId != sessionId) {
      return;
    }
    if (currentSession.isUserSpeaking) {
      // Queue until user finishes speaking (FR-07, BR-03).
      activeSession = currentSession.copyWith(
        queuedCoachingMoments: [...currentSession.queuedCoachingMoments, moment],
      );
    } else {
      activeSession = currentSession.copyWith(
        coachingMoments: [...currentSession.coachingMoments, moment],
      );
    }
    notifyListeners();
  }

  Future<void> _playAiAudio(Uint8List bytes, String sessionId) async {
    _lastAiAudioBytes = bytes;
    try {
      await _audio.playBytes(
        bytes,
        onPlaybackStarted: () {
          if (activeSession?.sessionId != sessionId) return;
          activeSession = activeSession?.copyWith(
            avatarState: AvatarState.speaking,
          );
          notifyListeners();
        },
      );
    } catch (e) {
      if (activeSession?.sessionId == sessionId) {
        errorMessage = 'Could not play AI audio: $e';
      }
    } finally {
      _finishAiSpeakingState(sessionId);
    }
  }

  Future<void> _finishAiAudioStream(String sessionId) async {
    await _audio.finishLivePcmStream();
    await _audio.waitForPlayback();
    _finishAiSpeakingState(sessionId);
  }

  void _finishAiSpeakingState(String sessionId) {
    if (activeSession?.sessionId != sessionId) return;
    final current = activeSession!;
    activeSession = current.copyWith(
      isAiSpeaking: false,
      avatarState: AvatarState.idle,
    );
    notifyListeners();
  }

  void _setConnectionError() {
    if (activeSession == null) return;
    activeSession = activeSession!.copyWith(
      connectionStatus: ConnectionStatus.error,
    );
    notifyListeners();
  }

  void _setLoading(bool value) {
    isLoading = value;
    notifyListeners();
  }

  void clearErrorMessage() {
    errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _voiceSub?.cancel();
    _driveSync?.dispose();
    _voiceProvider.dispose();
    _audio.dispose();
    super.dispose();
  }
}
