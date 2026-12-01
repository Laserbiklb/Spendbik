import 'package:flutter/material.dart';

import 'ui/motion.dart';

class AppColors {
  final Color bg;
  final Color card;
  final Color card2;
  final Color text;
  final Color muted;
  final Color line;
  final Color accent;
  final Color onAccent;
  final Color good;
  final Color warn;

  const AppColors({
    required this.bg,
    required this.card,
    required this.card2,
    required this.text,
    required this.muted,
    required this.line,
    required this.accent,
    required this.onAccent,
    required this.good,
    required this.warn,
  });

  static const AppColors dark = AppColors(
    bg: Color(0xFF0E0F13),
    card: Color(0xFF171921),
    card2: Color(0xFF222633),
    text: Color(0xFFF3F4F7),
    muted: Color(0xFF9CA3B4),
    line: Color(0xFF262A36),
    accent: Color(0xFFA78BFA),
    onAccent: Color(0xFF0E0F13),
    good: Color(0xFF34D399),
    warn: Color(0xFFFBBF24),
  );

  static const AppColors light = AppColors(
    bg: Color(0xFFF4F5F8),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFEEF0F5),
    text: Color(0xFF12141A),
    muted: Color(0xFF5B6272),
    line: Color(0xFFE3E6EE),
    accent: Color(0xFF6D4AFF),
    onAccent: Color(0xFFFFFFFF),
    good: Color(0xFF0A7F55),
    warn: Color(0xFF9A6200),
  );

  static AppColors of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

ThemeData buildTheme(Brightness b) {
  final c = b == Brightness.dark ? AppColors.dark : AppColors.light;
  final base = ThemeData(brightness: b);
  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: c.accent, brightness: b)
        .copyWith(surface: c.card),
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: SoftPageTransitionsBuilder(),
        TargetPlatform.iOS: SoftPageTransitionsBuilder(),
      },
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.card,
      modalBackgroundColor: c.card,
    ),
  );
}
