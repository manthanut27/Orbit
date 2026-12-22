import 'package:flutter/material.dart';

class OrbitTokens {
  // Color roles
  static const Color bgSurface = Color(0xFF0F131A);
  static const Color bgCard = Color(0xFF171C26);
  static const Color bgElevated = Color(0xFF1F2633);
  static const Color borderSubtle = Color(0xFF2B3445);
  static const Color borderFocus = Color(0xFF60A5FA);

  static const Color textPrimary = Color(0xFFF3F6FA);
  static const Color textSecondary = Color(0xFF9BA7B8);
  static const Color textMuted = Color(0xFF687588);

  static const Color accentPrimary = Color(0xFF3B82F6);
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
  static const double radiusMd = 12;
  static const double radiusLg = 16;

  // Motion
  static const Duration motionFast = Duration(milliseconds: 140);
  static const Duration motionNormal = Duration(milliseconds: 220);

  static ThemeData darkTheme({double surfaceOpacity = 0.94}) {
    final clamped = surfaceOpacity.clamp(0.55, 1.0);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgSurface.withValues(alpha: clamped),
      colorScheme: const ColorScheme.dark(
        primary: accentPrimary,
        secondary: accentPrimary,
        surface: bgCard,
        error: accentDanger,
        onPrimary: Colors.white,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: bgCard.withValues(alpha: clamped),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderSubtle, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgElevated,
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
      textTheme: const TextTheme(
        titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: textPrimary),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: textPrimary),
        bodyMedium: TextStyle(fontSize: 13, color: textPrimary),
        bodySmall: TextStyle(fontSize: 12, color: textSecondary),
      ),
    );
  }
}
