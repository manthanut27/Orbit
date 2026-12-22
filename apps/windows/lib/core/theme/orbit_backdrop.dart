import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'orbit_tokens.dart';

/// Recreates the 21st.dev "Ink Garden" ASCII/Dither effect on Flutter Canvas:
/// - renderMode: "dither", bgMode: "none" (#000000)
/// - cellSize: 9, coverage: 100, contrast: 158 (1.58x), density: 20
/// - tint: #3ca6ff, animated: true, animStyle: "pulse", animSpeed: 100, animIntensity: 60
class OrbitBackdrop extends StatefulWidget {
  final bool animate;

  const OrbitBackdrop({super.key, this.animate = true});

  @override
  State<OrbitBackdrop> createState() => _OrbitBackdropState();
}

class _OrbitBackdropState extends State<OrbitBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    if (widget.animate) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant OrbitBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) => CustomPaint(
          painter: _InkGardenDitherPainter(progress: _controller.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _InkGardenDitherPainter extends CustomPainter {
  final double progress;

  // Parameters matching the 21st.dev Ink Garden JSON preset
  static const double _cellSize = 9.0;
  static const double _contrast = 1.58;
  static const double _density = 0.20;
  static const double _animIntensity = 0.60;

  // 8x8 Bayer ordered-dither matrix (0..63 normalized)
  static const List<int> _bayer8x8 = [
     0, 32,  8, 40,  2, 34, 10, 42,
    48, 16, 56, 24, 50, 18, 58, 26,
    12, 44,  4, 36, 14, 46,  6, 38,
    60, 28, 52, 20, 62, 30, 54, 22,
     3, 35, 11, 43,  1, 33,  9, 41,
    51, 19, 59, 27, 49, 17, 57, 25,
    15, 47,  7, 39, 13, 45,  5, 37,
    63, 31, 55, 23, 61, 29, 53, 21,
  ];

  const _InkGardenDitherPainter({required this.progress});

  /// Procedural botanical "Ink Garden" luminance field (0..1)
  /// simulating organic stems, fronds, and blossoms at normalized coords (nx, ny).
  double _sampleInkGardenLuminance(double nx, double ny, double t) {
    // Flowing organic stems + leaf clusters
    final sway = math.sin(t + ny * 3.0) * 0.04;
    final x = nx + sway;

    // Primary botanical canopy & blooms
    final bloom1 = math.exp(-((x - 0.28) * (x - 0.28) * 14 + (ny - 0.35) * (ny - 0.35) * 10));
    final bloom2 = math.exp(-((x - 0.72) * (x - 0.72) * 12 + (ny - 0.42) * (ny - 0.42) * 14));
    final bloom3 = math.exp(-((x - 0.50) * (x - 0.50) * 10 + (ny - 0.68) * (ny - 0.68) * 12));

    // Organic leaf/frond interference ribs
    final fronds = 0.5 +
        0.5 *
            math.sin(x * 16.0 + math.cos(ny * 10.0) * 1.8) *
            math.cos(ny * 12.0 - math.sin(x * 9.0) * 1.4);

    // Stem curves
    final stem1 = math.exp(-math.pow((x - (0.30 + 0.08 * math.sin(ny * 5.0))) * 14, 2));
    final stem2 = math.exp(-math.pow((x - (0.70 - 0.07 * math.cos(ny * 4.5))) * 14, 2));

    double lum = (bloom1 * 0.85 + bloom2 * 0.75 + bloom3 * 0.65) * (0.45 + 0.55 * fronds);
    lum = math.max(lum, (stem1 + stem2) * 0.45);

    // Apply animStyle: "pulse" with animIntensity: 60%
    final pulse = 1.0 - _animIntensity * 0.35 * (0.5 - 0.5 * math.cos(t + (nx + ny) * 2.2));
    lum *= pulse;

    // Apply contrast: 158 (1.58x around 0.5 midpoint) and density: 20
    lum = ((lum - 0.5) * _contrast + 0.5 + (_density - 0.20) * 0.3).clamp(0.0, 1.0);
    return lum;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // bgMode: "none" -> pure #000000 void
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF000000));
    if (size.isEmpty) return;

    final cols = (size.width / _cellSize).ceil();
    final rows = (size.height / _cellSize).ceil();
    final t = progress * 2 * math.pi;

    final inkPaint = Paint()..style = PaintingStyle.fill;

    for (int r = 0; r < rows; r++) {
      final y = r * _cellSize;
      final ny = y / size.height;
      for (int c = 0; c < cols; c++) {
        final x = c * _cellSize;
        final nx = x / size.width;

        final lum = _sampleInkGardenLuminance(nx, ny, t);
        if (lum <= 0.04) continue;

        final bayerThreshold = (_bayer8x8[(r & 7) * 8 + (c & 7)] + 0.5) / 64.0;
        if (lum > bayerThreshold) {
          // Crisp monochrome ink + subtle #3ca6ff accent on mid-high luminance
          final isAccent = ((r + c) % 3 == 0) && lum > 0.45;
          inkPaint.color = isAccent
              ? OrbitTokens.accentPrimary.withValues(alpha: (lum * 0.42).clamp(0.08, 0.45))
              : Color.fromRGBO(235, 242, 250, (lum * 0.30).clamp(0.05, 0.32));

          // Draw crisp dithered sub-pixel block inside the 9px cell
          final dotSize = (_cellSize * 0.58).clamp(3.0, 6.0);
          final offset = (_cellSize - dotSize) * 0.5;
          canvas.drawRect(
            Rect.fromLTWH(x + offset, y + offset, dotSize, dotSize),
            inkPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _InkGardenDitherPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
