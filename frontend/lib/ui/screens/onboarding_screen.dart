import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/app_state.dart';
import '../widgets/interactive_avatar_picker.dart';
import 'conversation_screen.dart';

/// 4-step Onboarding & Login Wizard (Phase 2).
///
/// 1. Welcome / Auth Choice (Sign in & auto-restore, or create new account)
/// 2. Learner Details (name, native language, proficiency, interests chips)
/// 3. AI Companion & Coaching Config (InteractiveAvatarPicker + feedback pref)
/// 4. Cloud Backup Opt-In (Connect Google Drive or Skip for now)
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const int _totalSteps = 4;
  static const List<String> _suggestedInterests = [
    'Travel',
    'Technology',
    'Movies',
    'Career',
    'Food',
    'Sports',
    'Daily Life',
    'Books',
  ];

  int _step = 0;

  final _detailsFormKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nativeLangCtrl = TextEditingController(text: 'Urdu');
  final Set<String> _selectedInterests = {'Travel', 'Technology'};

  String _proficiencyLevel = 'intermediate';
  String _feedbackPreference = 'balanced';
  String _selectedAvatarId = 'avatar_1';
  final AudioPlayer _previewPlayer = AudioPlayer();

  @override
  void dispose() {
    unawaited(_previewPlayer.dispose());
    _nameCtrl.dispose();
    _nativeLangCtrl.dispose();
    super.dispose();
  }

  Future<void> _previewAvatarVoice(String avatarId) async {
    try {
      await _previewPlayer.stop();
      await _previewPlayer.setAsset('assets/voice_previews/$avatarId.wav');
      await _previewPlayer.play();
    } on PlayerException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Voice preview unavailable: ${error.message}')),
      );
    }
  }

  Future<void> _signInAndRestore() async {
    final appState = context.read<AppState>();
    try {
      final restored = await appState.signInAndCheckRestore();
      if (!mounted) return;
      if (restored) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ConversationScreen()),
        );
        return;
      }
      final displayName = appState.googleAccountDisplayName?.trim();
      if (displayName != null &&
          displayName.isNotEmpty &&
          _nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = displayName;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signed in! No previous backup found—let’s set up your profile.',
          ),
        ),
      );
      setState(() => _step = 1);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Google sign-in failed: $e')));
    }
  }

  Future<void> _completeOnboarding({required bool connectDrive}) async {
    final appState = context.read<AppState>();
    try {
      await appState.createProfile(
        name: _nameCtrl.text.trim(),
        nativeLanguage: _nativeLangCtrl.text.trim(),
        proficiencyLevel: _proficiencyLevel,
        interests: _selectedInterests.toList(),
        feedbackPreference: _feedbackPreference,
        selectedAvatarId: _selectedAvatarId,
      );

      if (connectDrive) {
        try {
          await appState.connectDriveBackup();
          await appState.backupNow();
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Profile created, but Drive backup skipped: $e'),
              ),
            );
          }
        }
      }

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const ConversationScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not create profile: $e')));
    }
  }

  void _nextStep() {
    if (_step == 1 && !(_detailsFormKey.currentState?.validate() ?? false)) {
      return;
    }
    if (_step < _totalSteps - 1) {
      setState(() => _step += 1);
    }
  }

  void _prevStep() {
    if (_step > 0) {
      setState(() => _step -= 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final isBusy = appState.isLoading || appState.isSyncingDrive;

    return Scaffold(
      appBar: AppBar(
        title: Image.asset('assets/logo-light.png', height: 28),
        leading: _step > 0
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: isBusy ? null : _prevStep,
              )
            : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_step > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Step ${_step + 1} of $_totalSteps',
                      style: Theme.of(context).textTheme.labelMedium
                          ?.copyWith(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (_step + 1) / _totalSteps,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: switch (_step) {
                    0 => _buildWelcomeStep(appState, isBusy),
                    1 => _buildLearnerDetailsStep(),
                    2 => _buildCompanionStep(),
                    _ => _buildBackupOptInStep(appState, isBusy),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeStep(AppState appState, bool isBusy) {
    return Column(
      key: const ValueKey('onboarding-step-welcome'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        const Icon(
          Icons.record_voice_over_rounded,
          size: 56,
          color: AppColors.primary,
        ),
        const SizedBox(height: 20),
        Text(
          'Welcome to TalkingBud',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Practice natural spoken English with gentle, real-time coaching.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 40),
        FilledButton(
          onPressed: isBusy ? null : () => setState(() => _step = 1),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Create a new account'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: isBusy ? null : _signInAndRestore,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          icon: const Icon(Icons.login),
          label: Text(
            appState.isSyncingDrive
                ? (appState.driveStatusMessage ??
                      'Checking for your TalkingBud backup...')
                : 'I already have an account',
          ),
        ),
      ],
    );
  }

  Widget _buildLearnerDetailsStep() {
    return Form(
      key: _detailsFormKey,
      child: Column(
        key: const ValueKey('onboarding-step-details'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tell us about yourself',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Your Name'),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter your name'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _nativeLangCtrl,
            decoration: const InputDecoration(labelText: 'Native Language'),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter your native language'
                : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _proficiencyLevel,
            decoration: const InputDecoration(labelText: 'Proficiency Level'),
            items: const [
              DropdownMenuItem(value: 'beginner', child: Text('Beginner')),
              DropdownMenuItem(value: 'elementary', child: Text('Elementary')),
              DropdownMenuItem(
                value: 'intermediate',
                child: Text('Intermediate'),
              ),
              DropdownMenuItem(
                value: 'upper_intermediate',
                child: Text('Upper Intermediate'),
              ),
            ],
            onChanged: (v) =>
                setState(() => _proficiencyLevel = v ?? 'intermediate'),
          ),
          const SizedBox(height: 16),
          Text(
            'Interests (optional)',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _suggestedInterests.map((interest) {
              final selected = _selectedInterests.contains(interest);
              return FilterChip(
                label: Text(interest),
                selected: selected,
                onSelected: (value) {
                  setState(() {
                    if (value) {
                      _selectedInterests.add(interest);
                    } else {
                      _selectedInterests.remove(interest);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 28),
          FilledButton(
            onPressed: _nextStep,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Widget _buildCompanionStep() {
    return Column(
      key: const ValueKey('onboarding-step-companion'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Choose your speaking partner',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Swipe to compare companions and tap one to preview their voice and animation.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        InteractiveAvatarPicker(
          selectedAvatarId: _selectedAvatarId,
          onSelected: (id) => setState(() => _selectedAvatarId = id),
          onPreviewVoice: _previewAvatarVoice,
        ),
        const SizedBox(height: 20),
        DropdownButtonFormField<String>(
          initialValue: _feedbackPreference,
          decoration: const InputDecoration(labelText: 'Feedback Preference'),
          items: const [
            DropdownMenuItem(value: 'minimal', child: Text('Minimal')),
            DropdownMenuItem(value: 'balanced', child: Text('Balanced')),
            DropdownMenuItem(value: 'detailed', child: Text('Detailed')),
          ],
          onChanged: (v) =>
              setState(() => _feedbackPreference = v ?? 'balanced'),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: _nextStep,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Continue'),
        ),
      ],
    );
  }

  Widget _buildBackupOptInStep(AppState appState, bool isBusy) {
    return Column(
      key: const ValueKey('onboarding-step-backup'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Icon(
          Icons.cloud_done_outlined,
          size: 56,
          color: AppColors.primary,
        ),
        const SizedBox(height: 16),
        Text(
          'Keep your progress safe',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Back up your profile, history, and recaps privately to your own '
          'Google Drive. Raw audio and full transcripts are never '
          'saved or uploaded.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 36),
        if (isBusy)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: LinearProgressIndicator(),
          ),
        FilledButton.icon(
          onPressed: isBusy
              ? null
              : () => _completeOnboarding(connectDrive: true),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('Connect Google Drive'),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: isBusy
              ? null
              : () => _completeOnboarding(connectDrive: false),
          child: const Text('Skip for now'),
        ),
      ],
    );
  }
}
