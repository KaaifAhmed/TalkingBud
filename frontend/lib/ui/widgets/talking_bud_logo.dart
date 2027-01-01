import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';

/// Shared TalkingBud brand mark (transparent icon + bold two-tone wordmark)
/// matching the splash screen. Avoids the faintly tinted background box seen
/// in the rasterized `logo-light.png` asset.
class TalkingBudLogo extends StatelessWidget {
  const TalkingBudLogo({
    super.key,
    this.iconSize = 28,
    this.fontSize = 20,
    this.spacing = 8,
  });

  final double iconSize;
  final double fontSize;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Image.asset(
          'assets/transparent-icon.png',
          width: iconSize,
          height: iconSize,
          fit: BoxFit.contain,
        ),
        SizedBox(width: spacing),
        Text.rich(
          TextSpan(
            style: GoogleFonts.plusJakartaSans(
              fontSize: fontSize,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
              height: 1.1,
            ),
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
      ],
    );
  }
}
