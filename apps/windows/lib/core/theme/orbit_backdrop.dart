import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'orbit_tokens.dart';

/// Native Flutter recreation of the 21st.dev mood board:
/// - ShaderAnimation: luminous RGB/cyan-white interference rings on a #000 void
/// - Ink Garden: 9px-cell ordered dither matrix tinted #3ca6ff with pulse animation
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
      duration: const Duration(seconds: 12),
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
        builder: (_, __) => CustomPaint(
          painter: _ShaderDitherPainter(progress: _controller.value),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ShaderDitherPainter extends CustomPainter {
  final double progress;

  // 4x4 Bayer matrix normalized to [0..1] for the Ink Garden dither pass
  static const List<double> _bayer4x4 = [
    0 / 16, 8 / 16, 2 / 16, 10 / 16,
    12 / 16, 4 / 16, 14 / 16, 6 / 16,
    3 / 16, 11 / 16, 1 / 16, 9 / 16,
    15 / 16, 7 / 16, 13 / 16, 5 / 16,
  ];

  const _ShaderDitherPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // 1. Pure void base (#04060A)
    canvas.drawRect(rect, Paint()..color = OrbitTokens.bgVoid);

    if (size.isEmpty) return;

    final center = Offset(size.width * 0.5, size.height * 0.45);
    final minDim = math.min(size.width, size.height);
    final t = progress * 2 * math.pi;

    // 2. ShaderAnimation interference rings (subtle, legible behind glass cards)
    for (int j = 0; j < 3; j++) {
      final channelColor = j == 0
          ? const Color(0xFF3CA6FF)
          : (j == 1 ? const Color(0xFF7DD3FC) : const Color(0xFFE2E8F0));

      for (int i = 1; i <= 4; i++) {
        final phase = ((progress + i * 0.14 - j * 0.025) % 1.0);
        final radius = minDim * (0.14 + phase * 0.72);
        final alpha = (1.0 - phase) * 0.10;
        if (alpha <= 0.005) continue;

        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2 + (i * 0.35)
          ..color = channelColor.withValues(alpha: alpha);

        canvas.drawCircle(center, radius, ringPaint);
      }
    }

    // 3. Ink Garden ordered dither grid (cellSize: 9, tint: #3ca6ff, animStyle: pulse)
    const double cellSize = 9.0;
    final double pulse = 0.55 + 0.45 * math.sin(t);
    final ditherPaint = Paint()..style = PaintingStyle.fill;

    final cols = (size.width / cellSize).ceil();
    final rows = (size.height / cellSize).ceil();

    // Stride to keep canvas paint ultra-fast at 60/144fps
    for (int r = 0; r < rows; r++) {
      final y = r * cellSize;
      for (int c = 0; c < cols; c++) {
        final x = c * cellSize;
        final dx = (x - center.dx) / (minDim * 0.55);
        final dy = (y - center.dy) / (minDim * 0.55);
        final dist = math.sqrt(dx * dx + dy * dy);
        final wave = math.max(0.0, 1.0 - (dist - 0.15).abs() * 1.15) * pulse;

        final threshold = _bayer4x4[(r % 4) * 4 + (c % 4)];
        if (wave > threshold * 0.85 && wave > 0.18) {
          ditherPaint.color = OrbitTokens.accentPrimary.withValues(
            alpha: (wave * 0.16).clamp(0.02, 0.18),
          );
          canvas.drawRect(
            Rect.fromLTWH(x + 2.5, y + 2.5, 3.0, 3.0),
            ditherPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ShaderDitherPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
