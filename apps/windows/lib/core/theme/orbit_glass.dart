import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'orbit_tokens.dart';

/// Power and accessibility tier governing adaptive glass blur.
enum OrbitGlassTier {
  acNormal,
  battery,
  lowBattery,
  highContrast;

  /// Effective Gaussian blur sigma for this tier.
  double sigmaFor(double requestedSigma) => switch (this) {
        OrbitGlassTier.acNormal => requestedSigma.clamp(
            OrbitTokens.blurCard,
            OrbitTokens.blurMax,
          ),
        OrbitGlassTier.battery => OrbitTokens.blurBattery,
        OrbitGlassTier.lowBattery => OrbitTokens.blurNone,
        OrbitGlassTier.highContrast => OrbitTokens.blurNone,
      };
}

/// Reusable Orbit Island surface container:
/// - Default (pitch-black): pure `#000000`, zero GPU blur lag, no outline (unless explicitly given).
/// - Optional Glass mode (`pitchBlack: false` or `useBlur: true`): `#0E0E10` translucent surface
///   with subtle `0.5px white@7%` hairline border and adaptive BackdropFilter when `useBlur` is true.
/// - Battery: low blur (sigma 6) when `useBlur` is true, or solid `#0E0E10`.
/// - Low battery / High contrast: NO BackdropFilter, solid opaque surface + crisp border.
///
/// Never animates blur sigma per frame.
class OrbitGlassSurface extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final bool useBlur;
  final bool pitchBlack;
  final Color? fillColor;
  final Color? borderColor;
  final double borderWidth;
  final bool showTopSheen;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry? padding;

  const OrbitGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = OrbitTokens.radiusMd,
    this.blurSigma = OrbitTokens.blurCard,
    this.useBlur = false,
    this.pitchBlack = true,
    this.fillColor,
    this.borderColor,
    this.borderWidth = 0.5,
    this.showTopSheen = false,
    this.onBattery = false,
    this.lowBattery = false,
    this.highContrast = false,
    this.boxShadow,
    this.padding,
  });

  OrbitGlassTier resolveTier(BuildContext context) {
    final sysHighContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    if (highContrast || sysHighContrast) return OrbitGlassTier.highContrast;
    if (lowBattery) return OrbitGlassTier.lowBattery;
    if (onBattery) return OrbitGlassTier.battery;
    return OrbitGlassTier.acNormal;
  }

  @override
  Widget build(BuildContext context) {
    final tier = resolveTier(context);
    final effectiveSigma =
        useBlur ? tier.sigmaFor(blurSigma) : OrbitTokens.blurNone;
    final radius = BorderRadius.circular(borderRadius);

    final Color resolvedFill = switch (tier) {
      OrbitGlassTier.acNormal => fillColor ??
          (pitchBlack
              ? OrbitTokens.ledgeBlack
              : (useBlur
                  ? OrbitTokens.ledgeGlassTint
                  : OrbitTokens.ledgeGlassSurface)),
      OrbitGlassTier.battery => fillColor ??
          (pitchBlack
              ? OrbitTokens.ledgeBlack
              : OrbitTokens.ledgeGlassSurface.withValues(alpha: 0.94)),
      OrbitGlassTier.lowBattery => fillColor ?? OrbitTokens.ledgeBlack,
      OrbitGlassTier.highContrast => Colors.black,
    };

    final Border? resolvedBorder = switch (tier) {
      OrbitGlassTier.highContrast => Border.all(
          color: Colors.white,
          width: 2.0,
        ),
      _ when borderColor != null => Border.all(
          color: borderColor!,
          width: borderWidth,
        ),
      _ when !pitchBlack => Border.all(
          color: OrbitTokens.ledgeGlassOutline,
          width: borderWidth,
        ),
      _ => null,
    };

    final innerContent = Stack(
      children: [
        if (padding != null) Padding(padding: padding!, child: child) else child,
        if (showTopSheen && !pitchBlack && tier == OrbitGlassTier.acNormal)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 1,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      OrbitTokens.sheenTop,
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: resolvedFill,
        borderRadius: radius,
        border: resolvedBorder,
        boxShadow: pitchBlack ? null : boxShadow,
      ),
      child: innerContent,
    );

    final clipped = ClipRRect(
      borderRadius: radius,
      child: effectiveSigma > 0
          ? BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: effectiveSigma,
                sigmaY: effectiveSigma,
              ),
              child: decorated,
            )
          : decorated,
    );

    return clipped;
  }
}
