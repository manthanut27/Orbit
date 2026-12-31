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

/// Exact Orbit Island proportions (logical pixels) from IslandMetrics.swift & DESIGN.md.
class IslandMetrics {
  const IslandMetrics._();

  // Nook (Home, Tray, Mirror, Clipboard, Notes)
  static const double nookWidth = 560;
  static const double nookBody = 120;
  static const double nookBodyTopInset = 10;
  static const double nookRow = 30;
  static const double nookRowGap = 8;
  static const double mediaCardWidth = 210;

  // Elongated layout (stretches across the top edge of the display)
  static const double elongatedMaxWidth = 1240;
  static const double elongatedScreenFraction = 0.8;
  static const double elongatedEdge = 40;

  // Grid launcher & specialised panels
  static const double launcherBody = 170;
  static const double launcherTile = 76;
  static const double launcherGap = 10;
  static const double aiUsageBody = 220;
  static const double calendarBody = 180;
  static const double searchBar = 40;

  // Pill & notch geometry
  static const double pillTop = 6;
  static const double pillCoreWidth = 76;
  static const double pillExpandedRadius = 46;
  static const double notchExpandedRadius = 46;
  static const double alertExpandedRadius = 30;
  static const double compactRadius = 18;
  static const double restingNotchRadius = 9;
  static const double compactFlare = 6;
  static const double expandedFlare = 10;
  static const double notchContentGap = 2;
  static const double notchBottomPadding = 14;
  static const double virtualNotchWidth = 180;
  static const double virtualNotchMinHeight = 32;

  // Interaction & hover
  static const double hoverScale = 1.05;
  static const double hitSlop = 4;
  static const double screenEdgeInset = 8;
  static const double windowMargin = 48;

  // Ear widths & ratios
  static const double musicEarTrim = 14;
  static const double alertEarWidth = 128;
  static const double namedAlertEarWidth = 156;
  static const double levelEarWidth = 96;
  static const double agentButtonWidth = 92;
  static const double agentButtonColumn = agentButtonWidth + 14;
  static const double nowPlayingAspect = 321.0 / 179.0;

  /// Computes the elongated panel width for a given screen logical width.
  static double elongatedWidthFor(double screenWidth) {
    final maxAllowed =
        (screenWidth - elongatedEdge * 2).clamp(0.0, elongatedMaxWidth);
    final desired =
        (screenWidth * elongatedScreenFraction).clamp(0.0, elongatedMaxWidth);
    return desired <= maxAllowed ? desired : maxAllowed;
  }

  /// Hover growth: 5% wider and taller, never less than 3 px per side and 2 px down.
  static Size hoverGrowth(Size size) {
    final dw = (size.width * (hoverScale - 1) / 2).roundToDouble();
    final dh = (size.height * (hoverScale - 1)).roundToDouble();
    return Size(dw < 3 ? 3 : dw, dh < 2 ? 2 : dh);
  }
}

/// Crisp damped spring durations & curves inspired by Orbit Island's Theme.swift.
class LedgeMotion {
  const LedgeMotion._();

  /// Opening an activity or drop (response 0.37, damping 0.65 — ~7% overshoot).
  static const Duration shapeOpen = Duration(milliseconds: 370);
  static const Curve shapeOpenCurve = Cubic(0.22, 1.15, 0.36, 1.0);

  /// Opening Home/nook panels (response 0.40, damping 0.74 — gentler overshoot on wide panel).
  static const Duration nookOpen = Duration(milliseconds: 400);
  static const Curve nookOpenCurve = Cubic(0.20, 1.08, 0.36, 1.0);

  /// Closing to a smaller view (response 0.38, critically damped — never bounces).
  static const Duration shapeClose = Duration(milliseconds: 320);
  static const Curve shapeCloseCurve = Curves.easeOutCubic;

  /// Retracting to hidden (smooth, deliberate, zero bounce).
  static const Duration hide = Duration(milliseconds: 420);
  static const Curve hideCurve = Curves.easeInOutCubic;

  /// Open notch growing or shrinking to fit content (response 0.38, damping 0.86).
  static const Duration resize = Duration(milliseconds: 380);
  static const Curve resizeCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Resting shape lifting under the pointer (response 0.32, damping 0.90).
  static const Duration hover = Duration(milliseconds: 320);
  static const Curve hoverCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Content crossfade timings (Theme.swift AnyTransition).
  static const Duration contentFadeIn = Duration(milliseconds: 180);
  static const Duration contentFadeOut = Duration(milliseconds: 140);
  static const Duration compactFadeOut = Duration(milliseconds: 80);
  static const Duration settings = Duration(milliseconds: 300);
  static const Duration reduced = Duration.zero;

  static Duration effective(
    Duration duration, {
    required bool reducedMotion,
  }) =>
      reducedMotion ? reduced : duration;
}

/// Orbit Island pitch-black Apple-inspired design tokens.
class OrbitTokens {
  // Primary pitch-black surfaces & optional Glass surface (#0E0E10 translucent)
  static const Color ledgeBlack = Color(0xFF000000);
  static const Color ledgeGlassSurface = Color(0xFF0E0E10);
  static const Color ledgeGlassTint = Color(0xCC0E0E10); // #0E0E10 @ 80%
  static const Color ledgeGlassOutline = Color(0x12FFFFFF); // white @ 7% (0.5px glass mode)

  // Apple dark-mode system colors (DESIGN.md / Theme.swift)
  static const Color ledgeOrange = Color(0xFFFF9F0A);
  static const Color ledgeGreen = Color(0xFF30D158);
  static const Color ledgeRed = Color(0xFFFF453A);
  static const Color ledgeYellow = Color(0xFFFFD60A);
  static const Color ledgeBlue = Color(0xFF0A84FF);

  // Neutral white overlays (DESIGN.md / Theme.swift)
  static const Color ledgeSecondaryText = Color(0x8CFFFFFF); // 55% white
  static const Color ledgeButtonFill = Color(0x2EFFFFFF); // 18% white
  static const Color ledgeHairline = Color(0x1AFFFFFF); // 10% white
  static const Color ledgeCardTint = Color(0x14FFFFFF); // 8% white

  // Primary surfaces (pitch-black default)
  static const Color bgCanvas = ledgeBlack;
  static const Color bgElevated = ledgeGlassSurface;
  static const Color bgSurfaceTint = ledgeGlassTint;
  static const Color bgSurfaceHover = ledgeCardTint;
  static const Color bgScrim = Color(0x99000000); // #000000 @ 60%

  static const Color borderHairline = ledgeHairline; // white @ 10%
  static const Color borderStrong = ledgeButtonFill; // white @ 18%
  static const Color sheenTop = Color(0x12FFFFFF); // white @ 7%

  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textSecondary = ledgeSecondaryText;
  static const Color textMuted = Color(0x66FFFFFF); // 40% white

  // Accent tokens mapped to Apple systemBlue
  static const Color accentPrimary = ledgeBlue;
  static const Color accentBright = ledgeBlue;
  static const Color accentSubtle = Color(0x290A84FF); // #0A84FF @ 16%

  // Semantic status colors (always pair with glyph & label)
  static const Color statusDone = ledgeGreen; // systemGreen
  static const Color statusWorking = ledgeBlue; // systemBlue
  static const Color statusPaused = ledgeOrange; // systemOrange
  static const Color statusError = ledgeRed; // systemRed
  static const Color statusIdle = Color(0xFF636366); // Dark-mode systemGray2
  static const Color statusUnknown = Color(0xFF636366);

  // Backward-compatible aliases for existing Orbit widgets
  static const Color bgVoid = ledgeBlack;
  static const Color bgSurface = ledgeBlack;
  static const Color bgCard = ledgeBlack;
  static const Color borderSubtle = borderHairline;
  static const Color borderGlow = accentPrimary;
  static const Color borderFocus = accentBright;
  static const Color accentSuccess = statusDone;
  static const Color accentWarning = statusPaused;
  static const Color accentDanger = statusError;

  // Typography families (graceful OS fallback to Segoe UI / SF Pro until bundled)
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

  // Type scale (aligned to DESIGN.md & existing Orbit hierarchy)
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
    fontSize: 42,
    height: 46 / 42,
    fontWeight: FontWeight.w300,
    letterSpacing: -0.8,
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

  // Spacing scale — 4px base
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 20;
  static const double space2xl = 24;
  static const double space3xl = 32;
  static const double gridStep = 8;

  // Radii scale
  static const double radiusXs = 6;
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 18;
  static const double radiusPill = 999;

  // Adaptive glass blur tiers (used only when optional Glass mode is enabled)
  static const double blurCard = 16.0;
  static const double blurPanel = 20.0;
  static const double blurMax = 24.0;
  static const double blurBattery = 6.0;
  static const double blurNone = 0.0;

  // Motion tokens
  static const Duration motionFast = Duration(milliseconds: 120);
  static const Duration motionStandard = Duration(milliseconds: 200);
  static const Duration motionNormal = motionStandard;
  static const Duration motionSpatial = Duration(milliseconds: 280);
  static const Duration motionDragLift = Duration(milliseconds: 140);
  static const Duration motionReduced = Duration.zero;

  static const Curve curveStandard = Curves.easeOutCubic;
  static const Curve curveSpatial = LedgeMotion.shapeOpenCurve;

  // Spring settle parameters
  static const double springMass = 1.0;
  static const double springStiffness = 420.0;
  static const double springDamping = 32.0;
  static const double dragLiftScale = 1.02;

  /// Returns [normal] unless reduced motion is active, in which case [Duration.zero].
  static Duration effectiveDuration(
    Duration normal, {
    required bool reducedMotion,
  }) =>
      reducedMotion ? motionReduced : normal;

  static ThemeData darkTheme({double surfaceOpacity = 1.0}) {
    final clamped = surfaceOpacity.clamp(0.55, 1.0);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontSans,
      scaffoldBackgroundColor: bgCanvas.withValues(alpha: clamped),
      colorScheme: const ColorScheme.dark(
        primary: accentPrimary,
        secondary: ledgeOrange,
        surface: bgCard,
        error: statusError,
        onPrimary: Colors.white,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: ledgeCardTint,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderHairline, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ledgeCardTint,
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
          foregroundColor: Colors.white,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: const BorderSide(color: borderStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm),
          ),
        ),
      ),
      textTheme: const TextTheme(
        displaySmall: typeDisplay,
        titleLarge: typeH1,
        titleMedium: typeH2,
        titleSmall: typeH3,
        bodyMedium: typeBody,
        bodySmall: TextStyle(
          fontFamily: fontSans,
          fontSize: 12,
          color: textSecondary,
        ),
        labelSmall: typeMicro,
      ),
    );
  }

  /// Windows High-Contrast override theme.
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
        displaySmall: TextStyle(
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        bodyMedium: TextStyle(fontSize: 13, color: Colors.white),
        bodySmall: TextStyle(fontSize: 12, color: Colors.white),
        labelSmall: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
