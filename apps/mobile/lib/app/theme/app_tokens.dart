import 'package:flutter/material.dart';

/// Brand colour inputs. The whole Material 3 colour scheme is derived from
/// [seed] (ARCHITECTURE §4.1: a single colour-scheme seed).
abstract final class AppColors {
  /// Deep teal: calm and trustworthy for a money app.
  static const Color seed = Color(0xFF0F766E);

  /// Saffron accent, used only in the brand mark.
  static const Color brandAccent = Color(0xFFF59E0B);
}

/// Spacing scale on a 4 dp grid.
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  /// Horizontal page padding.
  static const double page = 20;
}

/// Corner radii.
abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Layout breakpoints and content widths.
abstract final class AppBreakpoints {
  /// Max width of single-column content (auth forms, onboarding).
  static const double formMaxWidth = 460;

  /// Max width of dashboard content on tablets and large screens.
  static const double contentMaxWidth = 840;

  /// Width at which the dashboard switches to a wider layout.
  static const double medium = 600;
}

/// Animation durations and curves.
abstract final class AppMotion {
  static const Duration short = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 350);
  static const Duration long = Duration(milliseconds: 600);
  static const Curve emphasized = Curves.easeOutCubic;
}
