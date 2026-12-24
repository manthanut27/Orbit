import 'package:material_ui/material_ui.dart';

/// Semantic status tones paired with color, glyph, and label (never color alone).
enum OrbitStatusTone {
  done,
  working,
  paused,
  awaitingApproval,
  error,
  idle,
  unknown;

  Color get color => switch (this) {
        OrbitStatusTone.done => OrbitTokens.statusDone,
        OrbitStatusTone.working => OrbitTokens.statusWorking,
        OrbitStatusTone.paused => OrbitTokens.statusPaused,
        OrbitStatusTone.awaitingApproval => OrbitTokens.statusPaused,
        OrbitStatusTone.error => OrbitTokens.statusError,
        OrbitStatusTone.idle => OrbitTokens.statusIdle,
        OrbitStatusTone.unknown => OrbitTokens.statusUnknown,
      };

  IconData get icon => switch (this) {
        OrbitStatusTone.done => Icons.check_circle_outline,
        OrbitStatusTone.working => Icons.sync,
        OrbitStatusTone.paused => Icons.pause_circle_outline,
        OrbitStatusTone.awaitingApproval => Icons.shield_outlined,
        OrbitStatusTone.error => Icons.error_outline,
        OrbitStatusTone.idle => Icons.remove_circle_outline,
        OrbitStatusTone.unknown => Icons.help_outline,
      };

  String get label => switch (this) {
        OrbitStatusTone.done => 'Done',
        OrbitStatusTone.working => 'Working',
        OrbitStatusTone.paused => 'Paused',
        OrbitStatusTone.awaitingApproval => 'Awaiting Approval',
        OrbitStatusTone.error => 'Error',
        OrbitStatusTone.idle => 'Idle',
        OrbitStatusTone.unknown => 'Unknown',
      };
}

/// Dark Obsidian Glass design tokens defined in design.md.
class OrbitTokens {
  // Obsidian neutrals (design.md §2)
  static const Color bgCanvas = Color(0xFF090B0F);
  static const Color bgElevated = Color(0xFF0F131A);
  static const Color bgSurfaceTint = Color(0xB8161B24); // #161B24 @ 72%
  static const Color bgSurfaceHover = Color(0xD11E2531); // #1E2531 @ 82%
  static const Color bgScrim = Color(0x99090B0F); // #090B0F @ 60%

  static const Color borderHairline = Color(0x1AFFFFFF); // white @ 10%
  static const Color borderStrong = Color(0x2EFFFFFF); // white @ 18%
  static const Color sheenTop = Color(0x1FFFFFFF); // white @ 12%

  static const Color textPrimary = Color(0xFFF3F6FA);
  static const Color textSecondary = Color(0xFFA7B1C2);
  static const Color textMuted = Color(0xFF6F7A8D);

  // Electric slate-blue primary accent (design.md §2)
  static const Color accentPrimary = Color(0xFF60A5FA);
  static const Color accentBright = Color(0xFF38BDF8);
  static const Color accentSubtle = Color(0x2960A5FA); // #60A5FA @ 16%

  // Semantic status colors (design.md §2 — always pair with glyph & label)
  static const Color statusDone = Color(0xFF34D399); // Emerald
  static const Color statusWorking = Color(0xFF38BDF8); // Cyan/Blue
  static const Color statusPaused = Color(0xFFFBBF24); // Amber
  static const Color statusError = Color(0xFFFB7185); // Rose
  static const Color statusIdle = Color(0xFF64748B); // Muted Slate
  static const Color statusUnknown = Color(0xFF64748B); // Muted Slate

  // Backward-compatible aliases for existing Orbit widgets
  static const Color bgVoid = bgCanvas;
  static const Color bgSurface = bgElevated;
  static const Color bgCard = Color(0xFF161B24);
  static const Color borderSubtle = borderHairline;
  static const Color borderGlow = accentPrimary;
  static const Color borderFocus = accentBright;
  static const Color accentSuccess = statusDone;
  static const Color accentWarning = statusPaused;
  static const Color accentDanger = statusError;

  // Typography families (design.md §3; graceful OS fallback until assets bundled)
  static const String fontSans = 'Inter';
  static const String fontMono = 'JetBrains Mono';

  // Tabular numeric helper for timers, CPU/RAM/GPU stats, ports, battery %
  static TextStyle tabularStyle({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w400,
    Color color = textPrimary,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontMono,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  // Type scale (design.md §3)
  static const TextStyle typeDisplay = TextStyle(
    fontFamily: fontSans,
    fontSize: 32,
    height: 38 / 32,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.64,
    color: textPrimary,
  );
  static const TextStyle typeH1 = TextStyle(
    fontFamily: fontSans,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: textPrimary,
  );
  static const TextStyle typeH2 = TextStyle(
    fontFamily: fontSans,
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.15,
    color: textPrimary,
  );
  static const TextStyle typeH3 = TextStyle(
    fontFamily: fontSans,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w600,
    color: textPrimary,
  );
  static const TextStyle typeBody = TextStyle(
    fontFamily: fontSans,
    fontSize: 13,
    height: 19 / 13,
    fontWeight: FontWeight.w400,
    color: textPrimary,
  );
  static const TextStyle typeCompact = TextStyle(
    fontFamily: fontSans,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    color: textPrimary,
  );
  static const TextStyle typeMonoLarge = TextStyle(
    fontFamily: fontMono,
    fontSize: 28,
    height: 32 / 28,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.56,
    color: textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const TextStyle typeMono = TextStyle(
    fontFamily: fontMono,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w400,
    color: textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const TextStyle typeMicro = TextStyle(
    fontFamily: fontSans,
    fontSize: 10,
    height: 14 / 10,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.4,
    color: textSecondary,
  );

  // Spacing scale — 4px base (design.md §8)
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 20;
  static const double space2xl = 24;
  static const double space3xl = 32;
  static const double gridStep = 8;

  // Radii scale (design.md §8)
  static const double radiusXs = 6;
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 18;
  static const double radiusPill = 999;

  // Adaptive glass blur tiers (design.md §4)
  static const double blurCard = 16.0;
  static const double blurPanel = 20.0;
  static const double blurMax = 24.0;
  static const double blurBattery = 6.0;
  static const double blurNone = 0.0;

  // Motion tokens (design.md §5)
  static const Duration motionFast = Duration(milliseconds: 120);
  static const Duration motionStandard = Duration(milliseconds: 200);
  static const Duration motionNormal = motionStandard;
  static const Duration motionSpatial = Duration(milliseconds: 280);
  static const Duration motionDragLift = Duration(milliseconds: 140);
  static const Duration motionReduced = Duration.zero;

  static const Curve curveStandard = Curves.easeOutCubic;
  static const Curve curveSpatial = Curves.easeOutExpo;

  // Spring settle parameters (design.md §5)
  static const double springMass = 1.0;
  static const double springStiffness = 420.0;
  static const double springDamping = 32.0;
  static const double dragLiftScale = 1.02;

  /// Returns [normal] unless reduced motion is active, in which case [Duration.zero].
  static Duration effectiveDuration(Duration normal, {required bool reducedMotion}) =>
      reducedMotion ? motionReduced : normal;

  static ThemeData darkTheme({double surfaceOpacity = 0.94}) {
    final clamped = surfaceOpacity.clamp(0.55, 1.0);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontSans,
      scaffoldBackgroundColor: bgCanvas.withValues(alpha: clamped),
      colorScheme: const ColorScheme.dark(
        primary: accentPrimary,
        secondary: accentBright,
        surface: bgCard,
        error: statusError,
        onPrimary: Colors.black,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: bgCard.withValues(alpha: (clamped * 0.78).clamp(0.5, 0.94)),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderHairline, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: bgElevated.withValues(alpha: 0.90),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: accentPrimary, width: 1.5),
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
          side: const BorderSide(color: borderStrong),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSm)),
        ),
      ),
      textTheme: const TextTheme(
        displaySmall: typeDisplay,
        titleLarge: typeH1,
        titleMedium: typeH2,
        titleSmall: typeH3,
        bodyMedium: typeBody,
        bodySmall: TextStyle(fontFamily: fontSans, fontSize: 12, color: textSecondary),
        labelSmall: typeMicro,
      ),
    );
  }

  /// Windows High-Contrast override theme (design.md §2).
  /// Zero blur, opaque black window surface, crisp solid white borders & highlight accent.
  static ThemeData highContrastTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontSans,
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.highContrastDark(
        primary: Color(0xFFFFFF00),
        secondary: Color(0xFF00FFFF),
        surface: Colors.black,
        error: Color(0xFFFF6666),
        onPrimary: Colors.black,
        onSurface: Colors.white,
      ),
      cardTheme: CardThemeData(
        color: Colors.black,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: Colors.white, width: 2),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.black,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: Colors.white, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: Colors.white, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: Color(0xFFFFFF00), width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      dividerTheme: const DividerThemeData(color: Colors.white, thickness: 1),
      textTheme: const TextTheme(
        displaySmall: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: Colors.white),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white),
        titleSmall: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
        bodyMedium: TextStyle(fontSize: 13, color: Colors.white),
        bodySmall: TextStyle(fontSize: 12, color: Colors.white),
        labelSmall: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}
