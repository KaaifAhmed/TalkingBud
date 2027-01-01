import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../shared/widgets/companion/companion_personality.dart';
import '../../shared/widgets/companion/companion_state.dart';
import '../../shared/widgets/companion/conversation_companion.dart';
import '../../state/app_state.dart';
import '../widgets/interactive_avatar_picker.dart';
import '../widgets/talking_bud_logo.dart';
import 'conversation_screen.dart';

/// Upgraded 4-step Material 3 Onboarding & Login Wizard.
///
/// All primary and secondary actions are pinned to the bottom thumb zone.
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

  static const List<({String value, String label, String description})>
  _proficiencyOptions = [
    (
      value: 'beginner',
      label: 'Beginner',
      description: 'Simple words and short everyday sentences',
    ),
    (
      value: 'elementary',
      label: 'Elementary',
      description: 'Comfortable with basic phrases and questions',
    ),
    (
      value: 'intermediate',
      label: 'Intermediate',
      description: 'Can hold casual chats with occasional pauses',
    ),
    (
      value: 'upper_intermediate',
      label: 'Upper Intermediate',
      description: 'Speaks smoothly, refining nuance and flow',
    ),
  ];

  static const List<
    ({String value, String label, String description, IconData icon})
  >
  _feedbackOptions = [
    (
      value: 'minimal',
      label: 'Minimal',
      description:
          'Only flags major grammar or clarity issues every few turns so you stay in flow.',
      icon: Icons.spa_outlined,
    ),
    (
      value: 'balanced',
      label: 'Balanced',
      description:
          'Gentle corrections and helpful tips at a steady pace. Best for most learners.',
      icon: Icons.tune_rounded,
    ),
    (
      value: 'detailed',
      label: 'Detailed',
      description:
          'More frequent tips on grammar, vocabulary, and natural phrasing after each turn.',
      icon: Icons.auto_awesome_outlined,
    ),
  ];

  int _step = 0;

  final _detailsFormKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nativeLangCtrl = TextEditingController(text: 'Urdu');
  final Set<String> _selectedInterests = {'Travel', 'Technology'};

  String _proficiencyLevel = 'intermediate';
  String _feedbackPreference = 'balanced';
  String _selectedAvatarId = 'avatar_1';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nativeLangCtrl.dispose();
    super.dispose();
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Google sign-in failed: $e')),
      );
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
                content: Text(
                  'Profile created, but Drive backup skipped: $e',
                ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create profile: $e')),
      );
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

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: AppColors.primary),
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
        borderSide: const BorderSide(color: AppColors.sand),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
        borderSide: const BorderSide(color: AppColors.sand),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.6),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final isBusy = appState.isLoading || appState.isSyncingDrive;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        centerTitle: true,
        title: const TalkingBudLogo(),
        leading: _step > 0
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: isBusy ? null : _prevStep,
              )
            : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_step > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xxl,
                  AppSpacing.sm,
                  AppSpacing.xxl,
                  AppSpacing.sm,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Step ${_step + 1} of $_totalSteps',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(
                        AppSpacing.radiusPill,
                      ),
                      child: LinearProgressIndicator(
                        value: (_step + 1) / _totalSteps,
                        minHeight: 6,
                        backgroundColor: AppColors.sand,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  child: switch (_step) {
                    0 => _buildWelcomeContent(),
                    1 => _buildLearnerDetailsContent(),
                    2 => _buildCompanionContent(),
                    _ => _buildBackupOptInContent(),
                  },
                ),
              ),
            ),
            Container(
              padding: AppSpacing.bottomBarPadding,
              decoration: BoxDecoration(
                color: AppColors.background,
                border: Border(
                  top: BorderSide(
                    color: AppColors.sand.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: _buildBottomActions(appState, isBusy),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeContent() {
    return Column(
      key: const ValueKey('onboarding-step-welcome'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.xl),
        Center(
          child: ConversationCompanion(
            state: ConversationState.idle,
            audioLevel: 0.25,
            size: 168,
            personality: CompanionPersonality.forAvatar(_selectedAvatarId),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        Text(
          'Welcome to TalkingBud',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Practice natural spoken English with gentle, real-time coaching.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildLearnerDetailsContent() {
    return Form(
      key: _detailsFormKey,
      child: Column(
        key: const ValueKey('onboarding-step-details'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tell us about yourself',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'This helps your companion personalize topics and coaching.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          TextFormField(
            controller: _nameCtrl,
            textInputAction: TextInputAction.next,
            decoration: _inputDecoration(
              label: 'Your Name',
              hint: 'e.g., Ayesha or Ali',
              icon: Icons.person_outline_rounded,
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter your name'
                : null,
          ),
          const SizedBox(height: AppSpacing.lg),
          TextFormField(
            controller: _nativeLangCtrl,
            textInputAction: TextInputAction.done,
            decoration: _inputDecoration(
              label: 'Native Language',
              hint: 'e.g., Urdu, Spanish, Arabic',
              icon: Icons.translate_rounded,
            ),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter your native language'
                : null,
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Current English level',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ..._proficiencyOptions.map((option) {
            final selected = _proficiencyLevel == option.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: _SelectableOptionCard(
                title: option.label,
                description: option.description,
                selected: selected,
                onTap: () => setState(() => _proficiencyLevel = option.value),
              ),
            );
          }),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Interests (optional)',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: _suggestedInterests.map((interest) {
              final selected = _selectedInterests.contains(interest);
              return FilterChip(
                label: Text(interest),
                selected: selected,
                selectedColor: AppColors.surfaceBrand,
                checkmarkColor: AppColors.primary,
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
        ],
      ),
    );
  }

  Widget _buildCompanionContent() {
    return Column(
      key: const ValueKey('onboarding-step-companion'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Choose your speaking partner',
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Swipe to compare companions and tap one to preview their animation.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        InteractiveAvatarPicker(
          selectedAvatarId: _selectedAvatarId,
          onSelected: (id) => setState(() => _selectedAvatarId = id),
        ),
        const SizedBox(height: AppSpacing.xl),
        Text(
          'Feedback preference',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Choose how often your coach shares gentle tips during a chat.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        ..._feedbackOptions.map((option) {
          final selected = _feedbackPreference == option.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _SelectableOptionCard(
              title: option.label,
              description: option.description,
              icon: option.icon,
              selected: selected,
              onTap: () => setState(() => _feedbackPreference = option.value),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBackupOptInContent() {
    return Column(
      key: const ValueKey('onboarding-step-backup'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.xl),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              color: AppColors.surfaceBrand,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.cloud_done_outlined,
              size: 44,
              color: AppColors.primary,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        Text(
          'Keep your progress safe',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Optionally back up your profile, history, and recaps privately to '
          'your own Google Drive. Your raw audio and full transcripts are never saved.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.textSecondary,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomActions(AppState appState, bool isBusy) {
    if (_step == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: isBusy ? null : () => setState(() => _step = 1),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: AppSpacing.buttonPadding,
              shape: const StadiumBorder(),
            ),
            child: const Text('Create a new account'),
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: isBusy ? null : _signInAndRestore,
            style: OutlinedButton.styleFrom(
              padding: AppSpacing.buttonPadding,
              shape: const StadiumBorder(),
              side: const BorderSide(color: AppColors.sand),
              backgroundColor: AppColors.surface,
            ),
            icon: const Icon(Icons.login_rounded, size: 20),
            label: Text(
              appState.isSyncingDrive
                  ? (appState.driveStatusMessage ??
                        'Checking for your backup...')
                  : 'I already have an account',
            ),
          ),
        ],
      );
    }

    if (_step == _totalSteps - 1) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isBusy)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.md),
              child: LinearProgressIndicator(),
            ),
          FilledButton.icon(
            onPressed:
                isBusy ? null : () => _completeOnboarding(connectDrive: true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              padding: AppSpacing.buttonPadding,
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.cloud_upload_outlined),
            label: const Text('Connect Google Drive'),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextButton(
            onPressed:
                isBusy ? null : () => _completeOnboarding(connectDrive: false),
            child: const Text('Skip for now'),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: isBusy ? null : _nextStep,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          padding: AppSpacing.buttonPadding,
          shape: const StadiumBorder(),
        ),
        child: const Text('Continue'),
      ),
    );
  }
}

class _SelectableOptionCard extends StatelessWidget {
  const _SelectableOptionCard({
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: AppSpacing.cardPadding,
        decoration: BoxDecoration(
          color: selected ? AppColors.surfaceBrand : AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.sand,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 20,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Icon(
              selected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 20,
              color: selected ? AppColors.primary : AppColors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
