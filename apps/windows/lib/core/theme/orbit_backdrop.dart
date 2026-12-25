import 'dart:math' as math;
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'orbit_tokens.dart';

/// Immutable specification for a single Floating Paths cubic Bézier curve.
class FloatingPathSpec {
  final int index;
  final int position;
  final Path path;
  final double strokeWidth;
  final double opacity;
  final double durationSeconds;
  final double phaseOffset;

  const FloatingPathSpec({
    required this.index,
    required this.position,
    required this.path,
    required this.strokeWidth,
    required this.opacity,
    required this.durationSeconds,
    required this.phaseOffset,
  });
}

/// Native Flutter translation of 21st.dev `@bundui/components/floating-paths` (design.md §6):
/// - 36 cubic Bézier paths per layer (`position`: 1 and/or -1) inside a 696 x 316 viewBox
/// - Exact cubic Bézier formula with strokeWidth `0.5 + i * 0.03`
/// - Opacity calibrated for Dark Obsidian Glass (0.04–0.22)
/// - Deterministic seeded durations (20–30s linear loop — zero unseeded Random() jitter)
/// - `PathMetric.extractPath` traveling segment animation wrapped in `RepaintBoundary`
/// - Auto-pauses cleanly to a static painted frame on battery or reduced-motion
class OrbitBackdrop extends StatefulWidget {
  final bool animate;
  final bool onBattery;
  final bool reducedMotion;
  final bool dualLayer;
  final int position;
  final double intensity;

  static const int pathCount = 36;
  static const Size viewBoxSize = Size(696, 316);

  const OrbitBackdrop({
    super.key,
    this.animate = true,
    this.onBattery = false,
    this.reducedMotion = false,
    this.dualLayer = true,
    this.position = 1,
    this.intensity = 1.0,
  });

  /// Generates deterministic path specifications matching design.md §6.
  static List<FloatingPathSpec> buildPaths({
    required int position,
    int count = pathCount,
  }) {
    final rng = math.Random(position >= 0 ? 1337 : 7331);
    return List<FloatingPathSpec>.generate(count, (i) {
      final p = position.toDouble();
      final double startX = -(380.0 - i * 5.0 * p);
      final double startY = -(189.0 + i * 6.0);
      final double c1x = -(380.0 - i * 5.0 * p);
      final double c1y = -(189.0 + i * 6.0);
      final double c2x = -(312.0 - i * 5.0 * p);
      final double c2y = 216.0 - i * 6.0;
      final double midX = 152.0 - i * 5.0 * p;
      final double midY = 343.0 - i * 6.0;
      final double c3x = 616.0 - i * 5.0 * p;
      final double c3y = 470.0 - i * 6.0;
      final double endX = 684.0 - i * 5.0 * p;
      final double endY = 875.0 - i * 6.0;

      final path = Path()
        ..moveTo(startX, startY)
        ..cubicTo(c1x, c1y, c2x, c2y, midX, midY)
        ..cubicTo(c3x, c3y, endX, endY, endX, endY);

      final strokeWidth = 0.5 + i * 0.03;
      // Reference opacity (0.1 + i * 0.03) attenuated & clamped for Dark Obsidian Glass
      final rawOpacity = (0.1 + i * 0.03).clamp(0.1, 1.0);
      final opacity = (0.04 + (rawOpacity - 0.1) * 0.18).clamp(0.04, 0.22);
      final durationSeconds = 20.0 + rng.nextDouble() * 10.0;
      final phaseOffset = rng.nextDouble();

      return FloatingPathSpec(
        index: i,
        position: position,
        path: path,
        strokeWidth: strokeWidth,
        opacity: opacity,
        durationSeconds: durationSeconds,
        phaseOffset: phaseOffset,
      );
    }, growable: false);
  }

  @override
  State<OrbitBackdrop> createState() => _OrbitBackdropState();
}

class _OrbitBackdropState extends State<OrbitBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late List<FloatingPathSpec> _primarySpecs;
  late List<FloatingPathSpec> _mirroredSpecs;
  late List<PathMetric?> _primaryMetrics;
  late List<PathMetric?> _mirroredMetrics;

  // Base loop period for smooth normalized ticking (per-path speeds derived cleanly).
  static const Duration _tickDuration = Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    _rebuildSpecs();
    _controller = AnimationController(vsync: this, duration: _tickDuration);
  }

  void _rebuildSpecs() {
    _primarySpecs = OrbitBackdrop.buildPaths(position: widget.position);
    _primaryMetrics = _primarySpecs
        .map((s) {
          final metrics = s.path.computeMetrics().toList(growable: false);
          return metrics.isEmpty ? null : metrics.first;
        })
        .toList(growable: false);

    if (widget.dualLayer) {
      _mirroredSpecs = OrbitBackdrop.buildPaths(position: -widget.position);
      _mirroredMetrics = _mirroredSpecs
          .map((s) {
            final metrics = s.path.computeMetrics().toList(growable: false);
            return metrics.isEmpty ? null : metrics.first;
          })
          .toList(growable: false);
    } else {
      _mirroredSpecs = const [];
      _mirroredMetrics = const [];
    }
  }

  bool _shouldAnimate(BuildContext context) {
    final sysReduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    return widget.animate &&
        !widget.onBattery &&
        !widget.reducedMotion &&
        !sysReduced &&
        tickerEnabled &&
        widget.intensity > 0.005;
  }

  void _syncAnimationState(BuildContext context) {
    final active = _shouldAnimate(context);
    if (active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState(context);
  }

  @override
  void didUpdateWidget(covariant OrbitBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position ||
        oldWidget.dualLayer != widget.dualLayer) {
      _rebuildSpecs();
    }
    _syncAnimationState(context);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isStatic = !_shouldAnimate(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, _) => CustomPaint(
          painter: _FloatingPathsPainter(
            primarySpecs: _primarySpecs,
            primaryMetrics: _primaryMetrics,
            mirroredSpecs: _mirroredSpecs,
            mirroredMetrics: _mirroredMetrics,
            progress: isStatic ? 0.35 : _controller.value,
            intensity: widget.intensity.clamp(0.0, 1.0),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _FloatingPathsPainter extends CustomPainter {
  final List<FloatingPathSpec> primarySpecs;
  final List<PathMetric?> primaryMetrics;
  final List<FloatingPathSpec> mirroredSpecs;
  final List<PathMetric?> mirroredMetrics;
  final double progress;
  final double intensity;

  const _FloatingPathsPainter({
    required this.primarySpecs,
    required this.primaryMetrics,
    required this.mirroredSpecs,
    required this.mirroredMetrics,
    required this.progress,
    required this.intensity,
  });

  void _paintLayer(
    Canvas canvas,
    List<FloatingPathSpec> specs,
    List<PathMetric?> metrics,
  ) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final metric = metrics[i];
      if (metric == null || metric.length <= 0) continue;

      final alpha = (spec.opacity * intensity).clamp(0.0, 0.32);
      if (alpha <= 0.005) continue;

      paint
        ..strokeWidth = spec.strokeWidth
        ..color = const Color(0xFFE2E8F0).withValues(alpha: alpha);

      // Subtle full guide curve so static/paused frames remain rich and crisp.
      paint.color = const Color(0xFFE2E8F0).withValues(alpha: alpha * 0.45);
      canvas.drawPath(spec.path, paint);

      // Traveling segment via PathMetric.extractPath.
      final speedScale = 30.0 / spec.durationSeconds;
      final t = (progress * speedScale + spec.phaseOffset) % 1.0;
      final segmentLength = metric.length * (0.35 + (i % 5) * 0.06);
      final start = t * metric.length;
      final end = start + segmentLength;

      paint.color = const Color(0xFFF3F6FA).withValues(alpha: alpha);
      if (end <= metric.length) {
        canvas.drawPath(metric.extractPath(start, end), paint);
      } else {
        canvas.drawPath(metric.extractPath(start, metric.length), paint);
        canvas.drawPath(metric.extractPath(0, end - metric.length), paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = OrbitTokens.bgCanvas,
    );
    if (size.isEmpty || intensity <= 0.005) return;

    canvas.save();
    final scaleX = size.width / OrbitBackdrop.viewBoxSize.width;
    final scaleY = size.height / OrbitBackdrop.viewBoxSize.height;
    final scale = math.max(scaleX, scaleY);
    final dx = (size.width - OrbitBackdrop.viewBoxSize.width * scale) * 0.5;
    final dy = (size.height - OrbitBackdrop.viewBoxSize.height * scale) * 0.5;
    canvas.translate(dx, dy);
    canvas.scale(scale);

    _paintLayer(canvas, primarySpecs, primaryMetrics);
    if (mirroredSpecs.isNotEmpty) {
      _paintLayer(canvas, mirroredSpecs, mirroredMetrics);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FloatingPathsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.intensity != intensity ||
      oldDelegate.primarySpecs != primarySpecs ||
      oldDelegate.mirroredSpecs != mirroredSpecs;
}
