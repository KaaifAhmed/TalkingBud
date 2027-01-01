import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/coaching_moment.dart';
import '../../shared/widgets/companion/companion_personality.dart';
import '../../shared/widgets/companion/companion_state.dart';
import '../../shared/widgets/companion/conversation_companion.dart';
import '../../shared/widgets/companion/voice_waveform.dart';
import '../widgets/coaching_moment_card.dart';
import 'onboarding_screen.dart';

/// First-launch 3-slide USP story carousel shown between the Splash screen
/// and the Auth Choice / Onboarding wizard.
class IntroCarouselScreen extends StatefulWidget {
  const IntroCarouselScreen({super.key});

  @override
  State<IntroCarouselScreen> createState() => _IntroCarouselScreenState();
}

class _IntroCarouselScreenState extends State<IntroCarouselScreen> {
  static const int _slideCount = 3;
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToOnboarding() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => const OnboardingScreen(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _onPrimaryAction() {
    if (_currentPage < _slideCount - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      _goToOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLastSlide = _currentPage == _slideCount - 1;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: centered pagination dots + quiet Skip button.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(_slideCount, (index) {
                      final active = index == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: active ? 24 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: active
                              ? AppColors.primary
                              : AppColors.secondary.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      );
                    }),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _goToOnboarding,
                      child: Text(
                        'Skip',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Carousel slides.
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (index) => setState(() => _currentPage = index),
                children: const [
                  _IntroSlide(
                    visual: _VoicePracticeVisual(),
                    headline: 'Learn English with casual conversations.',
                    proofPoint:
                        'Chat live with a friendly AI partner that listens first and responds naturally—at your own pace.',
                  ),
                  _IntroSlide(
                    visual: _CoachingVisual(),
                    headline: 'Gentle hints in the moment, real recaps after.',
                    proofPoint:
                        'Get brief, level-appropriate tips without interrupting your flow, plus a clear summary when you finish.',
                  ),
                  _IntroSlide(
                    visual: _PrivacyVisual(),
                    headline: 'Your progress stays yours.',
                    proofPoint:
                        'Saved privately on your phone with optional Google Drive backup. Your raw audio and full transcripts are never stored.',
                  ),
                ],
              ),
            ),

            // Thumb-accessible bottom CTA.
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _onPrimaryAction,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.textInverse,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: const StadiumBorder(),
                  ),
                  child: Text(
                    isLastSlide ? 'Get Started' : 'Next',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IntroSlide extends StatelessWidget {
  const _IntroSlide({
    required this.visual,
    required this.headline,
    required this.proofPoint,
  });

  final Widget visual;
  final String headline;
  final String proofPoint;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        children: [
          Expanded(child: Center(child: visual)),
          const SizedBox(height: 16),
          Text(
            headline,
            textAlign: TextAlign.center,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            proofPoint,
            textAlign: TextAlign.center,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _VoicePracticeVisual extends StatelessWidget {
  const _VoicePracticeVisual();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConversationCompanion(
          state: ConversationState.speaking,
          audioLevel: 0.55,
          size: 180,
          personality: CompanionPersonality.forAvatar('avatar_1'),
        ),
        const SizedBox(height: 20),
        const SizedBox(
          width: 220,
          child: VoiceWaveform(
            audioLevel: 0.5,
            state: ConversationState.speaking,
          ),
        ),
      ],
    );
  }
}

class _CoachingVisual extends StatelessWidget {
  const _CoachingVisual();

  static const _sampleMoment = CoachingMoment(
    id: 'preview',
    category: 'correction',
    originalText: 'Yesterday I go to the park.',
    suggestedText: 'Yesterday I *went* to the park.',
    explanation:
        'Use past tense when talking about something that happened yesterday.',
  );

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceBrand,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: AppColors.secondary.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  '"That sounds lovely! Tell me more."',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          CoachingCard(
            moment: _sampleMoment,
            onFlag: () {},
          ),
        ],
      ),
    );
  }
}

class _PrivacyVisual extends StatelessWidget {
  const _PrivacyVisual();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: AppColors.sand),
        boxShadow: [
          BoxShadow(
            color: AppColors.charcoal.withValues(alpha: 0.05),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: AppColors.surfaceBrand,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              size: 36,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 20),
          const _PrivacyFeatureRow(
            icon: Icons.phone_android_rounded,
            label: 'Stored on your phone',
          ),
          const SizedBox(height: 10),
          const _PrivacyFeatureRow(
            icon: Icons.cloud_outlined,
            label: 'Optional Drive backup',
          ),
          const SizedBox(height: 10),
          const _PrivacyFeatureRow(
            icon: Icons.mic_off_outlined,
            label: 'No saved audio',
          ),
        ],
      ),
    );
  }
}

class _PrivacyFeatureRow extends StatelessWidget {
  const _PrivacyFeatureRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: AppColors.primary),
        const SizedBox(width: 10),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
