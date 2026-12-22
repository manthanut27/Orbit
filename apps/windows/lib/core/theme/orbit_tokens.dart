import 'package:flutter/material.dart';

class OrbitTokens {
  // 21st.dev ShaderAnimation + Ink Garden (#3ca6ff) Palette
  static const Color bgVoid = Color(0xFF04060A);
  static const Color bgSurface = Color(0xFF080C12);
  static const Color bgCard = Color(0xFF0D131D);
  static const Color bgElevated = Color(0xFF131B29);

  static const Color borderSubtle = Color(0xFF1E293B);
  static const Color borderGlow = Color(0xFF3CA6FF);
  static const Color borderFocus = Color(0xFF60B8FF);

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  static const Color accentPrimary = Color(0xFF3CA6FF); // Ink Garden tint
  static const Color accentSuccess = Color(0xFF22C55E);
  static const Color accentWarning = Color(0xFFF59E0B);
  static const Color accentDanger = Color(0xFFEF4444);

  // Spacing
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 24;

  // Radii
  static const double radiusSm = 8;
  static const double radiusMd = 14;
  static const double radiusLg = 18;

  // Motion
  static const Duration motionFast = Duration(milliseconds: 140);
  static const Duration motionNormal = Duration(milliseconds: 240);

  static ThemeData darkTheme({double surfaceOpacity = 0.94}) {
    final clamped = surfaceOpacity.clamp(0.55, 1.0);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgVoid.withValues(alpha: clamped),
      colorScheme: const ColorScheme.dark(
        primary: accentPrimary,
        secondary: accentPrimary,
        surface: bgCard,
        error: accentDanger,
        onPrimary: Colors.black,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: bgCard.withValues(alpha: (clamped * 0.86).clamp(0.5, 0.95)),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: BorderSide(color: borderSubtle.withValues(alpha: 0.9), width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgElevated.withValues(alpha: 0.85),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderFocus, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accentPrimary,
          foregroundColor: Colors.black,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSm)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: const BorderSide(color: borderSubtle),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSm)),
        ),
      ),
      textTheme: const TextTheme(
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: -0.3, color: textPrimary),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.2, color: textPrimary),
        bodyMedium: TextStyle(fontSize: 13, color: textPrimary),
        bodySmall: TextStyle(fontSize: 12, color: textSecondary),
      ),
    );
  }
}
