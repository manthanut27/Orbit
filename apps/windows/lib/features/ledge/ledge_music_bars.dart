import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Animated 4-capsule equalizer bars matching the Orbit Island Now Playing spec.
///
/// - 4 vertical capsules with staggered 1.2–1.9s loop durations while playing.
/// - Resting at 28% height when paused or when reduced motion is active.
/// - Wrapped in [RepaintBoundary] to isolate animation repaints.
class LedgeMusicBars extends StatefulWidget {
  final bool isPlaying;
  final Color color;
  final double height;
  final double? barWidth;
  final double? gap;
  final bool? reducedMotion;

  const LedgeMusicBars({
    super.key,
    required this.isPlaying,
    this.color = Colors.white,
    this.height = 14,
    this.barWidth,
    this.gap,
    this.reducedMotion,
  });

  static const int barCount = 4;
  static const double restingFraction = 0.28;

  @override
  State<LedgeMusicBars> createState() => _LedgeMusicBarsState();
}

class _LedgeMusicBarsState extends State<LedgeMusicBars>
    with TickerProviderStateMixin {
  static const List<Duration> _durations = [
    Duration(milliseconds: 1250),
    Duration(milliseconds: 1550),
    Duration(milliseconds: 1850),
    Duration(milliseconds: 1400),
  ];

  static const List<double> _phaseOffsets = [0.0, 0.35, 0.7, 0.2];
  static const List<double> _minFractions = [0.24, 0.30, 0.22, 0.28];
  static const List<double> _maxFractions = [0.95, 0.78, 1.0, 0.86];

  late final List<AnimationController> _controllers;
  bool _systemReducedMotion = false;

  bool get _shouldAnimate =>
      widget.isPlaying && !(widget.reducedMotion ?? _systemReducedMotion);

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(LedgeMusicBars.barCount, (index) {
      return AnimationController(
        vsync: this,
        duration: _durations[index],
        value: _phaseOffsets[index],
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _systemReducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant LedgeMusicBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.reducedMotion != widget.reducedMotion) {
      _syncPlayback();
    }
  }

  void _syncPlayback() {
    if (_shouldAnimate) {
      for (var i = 0; i < _controllers.length; i++) {
        final controller = _controllers[i];
        if (!controller.isAnimating) {
          controller.repeat();
        }
      }
    } else {
      for (final controller in _controllers) {
        if (controller.isAnimating) {
          controller.stop();
        }
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  double _barFraction(int index) {
    if (!_shouldAnimate) return LedgeMusicBars.restingFraction;
    final t = _controllers[index].value;
    // Smooth dual-harmonic wave for organic equalizer motion without sharp snaps.
    final wave = 0.5 +
        0.35 * math.sin(t * 2 * math.pi) +
        0.15 * math.sin(t * 4 * math.pi + _phaseOffsets[index] * math.pi);
    final clamped = wave.clamp(0.0, 1.0);
    return _minFractions[index] +
        (_maxFractions[index] - _minFractions[index]) * clamped;
  }

  @override
  Widget build(BuildContext context) {
    final effectiveBarWidth =
        widget.barWidth ?? (widget.height * 0.17).clamp(2.0, 4.0);
    final effectiveGap = widget.gap ?? (widget.height * 0.14).clamp(1.5, 3.0);
    final totalWidth = effectiveBarWidth * LedgeMusicBars.barCount +
        effectiveGap * (LedgeMusicBars.barCount - 1);

    return RepaintBoundary(
      child: Semantics(
        label: widget.isPlaying ? 'Audio playing' : 'Audio paused',
        child: SizedBox(
          width: totalWidth,
          height: widget.height,
          child: AnimatedBuilder(
            animation: Listenable.merge(_controllers),
            builder: (context, _) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: List.generate(LedgeMusicBars.barCount, (index) {
                  final barHeight = (widget.height * _barFraction(index))
                      .clamp(effectiveBarWidth, widget.height);
                  return Container(
                    width: effectiveBarWidth,
                    height: barHeight,
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(effectiveBarWidth),
                    ),
                  );
                }),
              );
            },
          ),
        ),
      ),
    );
  }
}
