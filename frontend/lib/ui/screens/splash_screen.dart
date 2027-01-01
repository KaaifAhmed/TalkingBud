import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/app_state.dart';
import 'conversation_screen.dart';
import 'intro_carousel_screen.dart';

/// Minimal Material 3 splash screen with the classic logo-then-wordmark reveal:
/// 1. Waits briefly for first frame settle to avoid cold-start jank.
/// 2. Logo zooms slightly in the center.
/// 3. Logo glides to the left while "TalkingBud" reveals left-to-right from
///    behind the icon.
/// 4. Smoothly fades into the restored session or first-launch intro carousel.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoScale;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _textReveal;
  late final Animation<double> _textOpacity;
  late final Animation<Offset> _textSlide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    // Phase 1: Gentle center zoom-in (0.0 -> 0.44)
    _logoOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.22, curve: Curves.easeOut),
    );
    _logoScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.78, end: 1.08)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 60,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.08, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 40,
      ),
    ]).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.44),
      ),
    );

    // Phase 2: Slide logo left as text reveals left-to-right (0.46 -> 0.94)
    _textReveal = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.46, 0.94, curve: Curves.easeOutCubic),
    );
    _textOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.50, 0.96, curve: Curves.easeOut),
    );
    _textSlide = Tween<Offset>(
      begin: const Offset(-0.20, 0.0),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.46, 0.94, curve: Curves.easeOutCubic),
      ),
    );

    _runStartup();
  }

  Future<void> _runStartup() async {
    final restoreFuture = context.read<AppState>().tryRestoreSession();

    // Wait for the first frame and a brief settle so cold-start jank finishes
    // before the reveal animation begins.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    final animFuture = _controller.forward();
    final results = await Future.wait<Object?>([restoreFuture, animFuture]);
    final restored = (results.first as bool?) ?? false;

    // Comfortable hold so the completed wordmark reads clearly.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;

    final nextPage =
        restored ? const ConversationScreen() : const IntroCarouselScreen();
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (_, _, _) => nextPage,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = GoogleFonts.plusJakartaSans(
      fontSize: 30,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      height: 1.1,
    );

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                FadeTransition(
                  opacity: _logoOpacity,
                  child: ScaleTransition(
                    scale: _logoScale,
                    child: Image.asset(
                      'assets/transparent-icon.png',
                      width: 64,
                      height: 64,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                ClipRect(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: _textReveal.value,
                    child: FadeTransition(
                      opacity: _textOpacity,
                      child: SlideTransition(
                        position: _textSlide,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text.rich(
                            TextSpan(
                              style: baseStyle,
                              children: const [
                                TextSpan(
                                  text: 'Talking',
                                  style: TextStyle(color: AppColors.primary),
                                ),
                                TextSpan(
                                  text: 'Bud',
                                  style: TextStyle(color: AppColors.secondary),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
