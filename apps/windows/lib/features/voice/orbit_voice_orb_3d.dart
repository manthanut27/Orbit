import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/orbit_tokens.dart';
import 'voice_control_sheet.dart';

/// Interactive, GPU-light 3D-projected orbital core driven by [VoiceControlUiState].
///
/// Uses a pure [CustomPainter] with rotation matrices, perspective division,
/// depth-sorted Fibonacci lattice particles, and tilted great-circle rings.
/// Honors [MediaQuery.maybeDisableAnimationsOf] by halting animation ticks
/// cleanly when reduced motion is enabled.
class OrbitVoiceOrb3D extends StatefulWidget {
  final VoiceControlUiState state;
  final double size;

  const OrbitVoiceOrb3D({
    super.key,
    required this.state,
    this.size = 104,
  });

  @override
  State<OrbitVoiceOrb3D> createState() => _OrbitVoiceOrb3DState();
}

class _OrbitVoiceOrb3DState extends State<OrbitVoiceOrb3D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final ValueNotifier<Offset> _hoverTilt = ValueNotifier<Offset>(Offset.zero);
  late final Listenable _repaint;
  bool _reducedMotion = false;

  static const Duration _baseCycle = Duration(seconds: 12);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _baseCycle);
    _repaint = Listenable.merge([_controller, _hoverTilt]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationState();
  }

  @override
  void didUpdateWidget(covariant OrbitVoiceOrb3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _syncAnimationState();
    }
  }

  void _syncAnimationState() {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _reducedMotion = disableAnimations;
    if (_reducedMotion) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      // Keep a pleasant static angle when reduced motion is active.
      _controller.value = 0.18;
      return;
    }
    if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  void _handleHover(PointerEvent event) {
    final half = widget.size * 0.5;
    if (half <= 0) return;
    final dx = ((event.localPosition.dx - half) / half).clamp(-1.0, 1.0);
    final dy = ((event.localPosition.dy - half) / half).clamp(-1.0, 1.0);
    _hoverTilt.value = Offset(dx, dy);
  }

  void _handleExit(PointerEvent event) {
    _hoverTilt.value = Offset.zero;
  }

  @override
  void dispose() {
    _controller.dispose();
    _hoverTilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _OrbPalette.forState(widget.state);
    return Semantics(
      label: 'Voice orb status: ${widget.state.name}',
      child: RepaintBoundary(
        child: MouseRegion(
          onEnter: _handleHover,
          onHover: _handleHover,
          onExit: _handleExit,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: CustomPaint(
              painter: _OrbitVoiceOrbPainter(
                state: widget.state,
                palette: palette,
                controller: _controller,
                hoverTilt: _hoverTilt,
                reducedMotion: _reducedMotion,
                repaint: _repaint,
              ),
              isComplex: true,
              willChange: !_reducedMotion,
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbPalette {
  final Color primary;
  final Color secondary;
  final Color core;
  final Color halo;
  final double spinSpeed;
  final double opacityScale;

  const _OrbPalette({
    required this.primary,
    required this.secondary,
    required this.core,
    required this.halo,
    required this.spinSpeed,
    required this.opacityScale,
  });

  factory _OrbPalette.forState(VoiceControlUiState state) {
    return switch (state) {
      VoiceControlUiState.idle => const _OrbPalette(
          primary: OrbitTokens.accentPrimary,
          secondary: OrbitTokens.statusIdle,
          core: OrbitTokens.accentPrimary,
          halo: OrbitTokens.accentPrimary,
          spinSpeed: 1.0,
          opacityScale: 0.90,
        ),
      VoiceControlUiState.listening => const _OrbPalette(
          primary: OrbitTokens.accentBright,
          secondary: OrbitTokens.accentPrimary,
          core: Color(0xFFBAE6FD),
          halo: OrbitTokens.accentBright,
          spinSpeed: 2.2,
          opacityScale: 1.0,
        ),
      VoiceControlUiState.transcribing => const _OrbPalette(
          primary: OrbitTokens.accentBright,
          secondary: OrbitTokens.accentPrimary,
          core: Color(0xFFE0F2FE),
          halo: OrbitTokens.accentPrimary,
          spinSpeed: 4.0,
          opacityScale: 1.0,
        ),
      VoiceControlUiState.review => const _OrbPalette(
          primary: OrbitTokens.statusDone,
          secondary: OrbitTokens.accentPrimary,
          core: Color(0xFFA7F3D0),
          halo: OrbitTokens.statusDone,
          spinSpeed: 1.15,
          opacityScale: 0.96,
        ),
      VoiceControlUiState.permissionDenied => const _OrbPalette(
          primary: OrbitTokens.statusPaused,
          secondary: OrbitTokens.statusError,
          core: OrbitTokens.statusPaused,
          halo: OrbitTokens.statusPaused,
          spinSpeed: 0.65,
          opacityScale: 0.80,
        ),
      VoiceControlUiState.error => const _OrbPalette(
          primary: OrbitTokens.statusError,
          secondary: OrbitTokens.statusPaused,
          core: OrbitTokens.statusError,
          halo: OrbitTokens.statusError,
          spinSpeed: 0.70,
          opacityScale: 0.84,
        ),
      VoiceControlUiState.micUnavailable => const _OrbPalette(
          primary: OrbitTokens.statusIdle,
          secondary: OrbitTokens.textMuted,
          core: OrbitTokens.statusIdle,
          halo: OrbitTokens.statusIdle,
          spinSpeed: 0.40,
          opacityScale: 0.50,
        ),
    };
  }
}

class _Vec3 {
  final double x;
  final double y;
  final double z;

  const _Vec3(this.x, this.y, this.z);
}

class _ProjectedDot {
  final double x;
  final double y;
  final double z;
  final double scale;
  final int index;

  const _ProjectedDot(this.x, this.y, this.z, this.scale, this.index);
}

class _OrbitVoiceOrbPainter extends CustomPainter {
  final VoiceControlUiState state;
  final _OrbPalette palette;
  final AnimationController controller;
  final ValueNotifier<Offset> hoverTilt;
  final bool reducedMotion;

  _OrbitVoiceOrbPainter({
    required this.state,
    required this.palette,
    required this.controller,
    required this.hoverTilt,
    required this.reducedMotion,
    required Listenable repaint,
  }) : super(repaint: repaint);

  static const int _particleCount = 96;
  static const int _ringSegments = 56;
  static const double _fov = 3.2;

  static final List<_Vec3> _spherePoints = _buildFibonacciSphere(_particleCount);
  static final List<_Vec3> _baseRingPoints = _buildUnitCircle(_ringSegments);

  static List<_Vec3> _buildFibonacciSphere(int count) {
    final pts = <_Vec3>[];
    final goldenAngle = math.pi * (3.0 - math.sqrt(5.0));
    for (var i = 0; i < count; i++) {
      final y = 1.0 - (i / (count - 1)) * 2.0;
      final r = math.sqrt(math.max(0.0, 1.0 - y * y));
      final theta = goldenAngle * i;
      pts.add(_Vec3(math.cos(theta) * r, y, math.sin(theta) * r));
    }
    return pts;
  }

  static List<_Vec3> _buildUnitCircle(int segments) {
    final pts = <_Vec3>[];
    for (var i = 0; i < segments; i++) {
      final a = (i / segments) * math.pi * 2.0;
      pts.add(_Vec3(math.cos(a), math.sin(a), 0.0));
    }
    return pts;
  }

  _Vec3 _rotate(_Vec3 p, double rx, double ry, double rz) {
    // Rotate around X
    final cx = math.cos(rx);
    final sx = math.sin(rx);
    final y1 = p.y * cx - p.z * sx;
    final z1 = p.y * sx + p.z * cx;
    final x1 = p.x;

    // Rotate around Y
    final cy = math.cos(ry);
    final sy = math.sin(ry);
    final x2 = x1 * cy + z1 * sy;
    final z2 = -x1 * sy + z1 * cy;
    final y2 = y1;

    // Rotate around Z
    final cz = math.cos(rz);
    final sz = math.sin(rz);
    final x3 = x2 * cz - y2 * sz;
    final y3 = x2 * sz + y2 * cz;

    return _Vec3(x3, y3, z2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final minDim = math.min(size.width, size.height);
    final baseRadius = minDim * 0.34;
    final t = controller.value * math.pi * 2.0;
    final tilt = hoverTilt.value;
    final alpha = palette.opacityScale;

    // Subtle breathing pulse for active states.
    final double pulse = reducedMotion
        ? 0.0
        : switch (state) {
            VoiceControlUiState.listening => math.sin(t * 6.0) * 0.07,
            VoiceControlUiState.transcribing => math.sin(t * 9.0) * 0.04,
            VoiceControlUiState.review => math.sin(t * 2.0) * 0.025,
            VoiceControlUiState.idle => math.sin(t * 1.5) * 0.018,
            _ => 0.0,
          };

    final radius = baseRadius * (1.0 + pulse);

    // 1. Soft outer ambient halo
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.halo.withValues(alpha: 0.24 * alpha),
          palette.halo.withValues(alpha: 0.06 * alpha),
          palette.halo.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: minDim * 0.5));
    canvas.drawCircle(center, minDim * 0.5, haloPaint);

    // 2. Expanding sonar pulse rings during listening
    if (state == VoiceControlUiState.listening && !reducedMotion) {
      for (var i = 0; i < 2; i++) {
        final phase = (controller.value * 2.0 + i * 0.5) % 1.0;
        final ringR = radius * (1.05 + phase * 0.42);
        final ringAlpha = (1.0 - phase) * 0.38;
        final sonarPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = palette.primary.withValues(alpha: ringAlpha);
        canvas.drawCircle(center, ringR, sonarPaint);
      }
    }

    // 3. Soft dark obsidian sphere backing with specular inner highlight
    final spherePaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(-0.28 + tilt.dx * 0.2, -0.32 + tilt.dy * 0.2),
        radius: 0.95,
        colors: [
          palette.core.withValues(alpha: 0.40 * alpha),
          palette.primary.withValues(alpha: 0.14 * alpha),
          OrbitTokens.bgCanvas.withValues(alpha: 0.72),
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, spherePaint);

    // 4. Crisp subtle rim outline
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..color = palette.primary.withValues(alpha: 0.26 * alpha);
    canvas.drawCircle(center, radius, rimPaint);

    final yaw = t * palette.spinSpeed + tilt.dx * 0.65;
    final pitch = 0.38 + math.sin(t * 0.7) * 0.12 - tilt.dy * 0.55;

    // 5. Tilted 3D orbital rings (back-half & front-half depth-weighted)
    _drawOrbitalRing(
      canvas,
      center,
      radius * 1.12,
      rx: pitch + 0.85,
      ry: yaw * 0.8,
      rz: 0.35,
      color: palette.primary,
      baseAlpha: (state == VoiceControlUiState.transcribing ? 0.68 : 0.45) * alpha,
      strokeWidth: state == VoiceControlUiState.listening ? 1.35 : 1.05,
    );
    _drawOrbitalRing(
      canvas,
      center,
      radius * 1.04,
      rx: pitch - 0.55,
      ry: -yaw * (state == VoiceControlUiState.transcribing ? 1.35 : 0.65),
      rz: -0.52,
      color: palette.secondary,
      baseAlpha: 0.38 * alpha,
      strokeWidth: 0.95,
    );
    if (state == VoiceControlUiState.listening ||
        state == VoiceControlUiState.transcribing ||
        state == VoiceControlUiState.review) {
      _drawOrbitalRing(
        canvas,
        center,
        radius * 1.22,
        rx: 1.35 + tilt.dy * 0.35,
        ry: yaw * 1.1,
        rz: 0.15,
        color: palette.primary,
        baseAlpha: 0.28 * alpha,
        strokeWidth: 0.85,
      );
    }

    // 6. Project & depth-sort Fibonacci lattice shell particles
    final projected = <_ProjectedDot>[];
    for (var i = 0; i < _spherePoints.length; i++) {
      final r = _rotate(_spherePoints[i], pitch, yaw, 0.0);
      final scale = _fov / (_fov + r.z);
      final px = center.dx + r.x * radius * scale;
      final py = center.dy + r.y * radius * scale;
      projected.add(_ProjectedDot(px, py, r.z, scale, i));
    }
    projected.sort((a, b) => b.z.compareTo(a.z));

    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (final p in projected) {
      // Normalized depth: 0 = far back, 1 = front
      final depth = ((1.0 - p.z) * 0.5).clamp(0.0, 1.0);
      final dotAlpha = (0.14 + depth * 0.78) * alpha;
      final dotRadius = (0.65 + depth * 1.25) * p.scale;
      final useSecondary = p.index % 3 == 0;
      dotPaint.color = (useSecondary ? palette.secondary : palette.primary)
          .withValues(alpha: dotAlpha);
      canvas.drawCircle(Offset(p.x, p.y), dotRadius, dotPaint);
    }

    // 7. Specular core glow
    final coreR = radius * (state == VoiceControlUiState.listening ? 0.34 : 0.26);
    final corePaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.core.withValues(alpha: 0.85 * alpha),
          palette.primary.withValues(alpha: 0.32 * alpha),
          palette.primary.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: coreR));
    canvas.drawCircle(center, coreR, corePaint);
  }

  void _drawOrbitalRing(
    Canvas canvas,
    Offset center,
    double radius, {
    required double rx,
    required double ry,
    required double rz,
    required Color color,
    required double baseAlpha,
    required double strokeWidth,
  }) {
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth;

    Offset? prev;
    double prevZ = 0;

    for (var i = 0; i <= _baseRingPoints.length; i++) {
      final raw = _baseRingPoints[i % _baseRingPoints.length];
      final r = _rotate(raw, rx, ry, rz);
      final scale = _fov / (_fov + r.z);
      final pt = Offset(
        center.dx + r.x * radius * scale,
        center.dy + r.y * radius * scale,
      );

      if (prev != null) {
        final avgZ = (prevZ + r.z) * 0.5;
        final depth = ((1.0 - avgZ) * 0.5).clamp(0.0, 1.0);
        ringPaint.color = color.withValues(alpha: baseAlpha * (0.28 + depth * 0.72));
        canvas.drawLine(prev, pt, ringPaint);
      }

      prev = pt;
      prevZ = r.z;
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitVoiceOrbPainter oldDelegate) {
    return oldDelegate.state != state ||
        oldDelegate.reducedMotion != reducedMotion ||
        oldDelegate.palette != palette;
  }
}
