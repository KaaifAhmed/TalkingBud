import 'package:flutter/widgets.dart';

/// Centralized spacing, padding, and corner-radius tokens for TalkingBud.
///
/// Use these constants across screens and widgets to keep visual rhythm
/// consistent throughout the app.
class AppSpacing {
  const AppSpacing._();

  // Base spacing scale (4pt grid)
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  // Standard layout paddings
  static const EdgeInsets screenPadding = EdgeInsets.symmetric(
    horizontal: xxl,
    vertical: lg,
  );
  static const EdgeInsets bottomBarPadding = EdgeInsets.fromLTRB(
    xxl,
    md,
    xxl,
    xxl,
  );
  static const EdgeInsets cardPadding = EdgeInsets.all(lg);
  static const EdgeInsets buttonPadding = EdgeInsets.symmetric(
    horizontal: xxl,
    vertical: lg,
  );

  // Corner radii
  static const double radiusInput = 16;
  static const double radiusCard = 20;
  static const double radiusPill = 999;
}
