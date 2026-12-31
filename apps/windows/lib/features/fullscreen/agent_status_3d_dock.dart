import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';

/// Geometric avatar kind for each AI agent card.
/// Ready to be swapped for a Tripo `.glb` model renderer when 3D assets are available.
enum AgentAvatarKind {
  octahedron,
  prism,
  orbital,
}

/// Static descriptor for an AI agent shown in [AgentStatus3DDock].
class AgentDockDescriptor {
  final String source;
  final String displayName;
  final AgentAvatarKind avatarKind;
  final Color accentColor;
  /// Placeholder asset slot for a future Tripo `.glb` model.
  final String modelAssetSlot;

  const AgentDockDescriptor({
    required this.source,
    required this.displayName,
    required this.avatarKind,
    required this.accentColor,
    required this.modelAssetSlot,
  });
}

const List<AgentDockDescriptor> kDefaultAgentDockDescriptors = [
  AgentDockDescriptor(
    source: 'antigravity',
    displayName: 'Antigravity',
    avatarKind: AgentAvatarKind.octahedron,
    accentColor: OrbitTokens.accentPrimary,
    modelAssetSlot: 'assets/models/antigravity_core.glb',
  ),
  AgentDockDescriptor(
    source: 'claude_desktop',
    displayName: 'Claude',
    avatarKind: AgentAvatarKind.prism,
    accentColor: Color(0xFFF59E0B),
    modelAssetSlot: 'assets/models/claude_prism.glb',
  ),
  AgentDockDescriptor(
    source: 'chatgpt_desktop',
    displayName: 'ChatGPT',
    avatarKind: AgentAvatarKind.orbital,
    accentColor: Color(0xFF10B981),
    modelAssetSlot: 'assets/models/chatgpt_orbital.glb',
  ),
];

/// Resolved visual representation of an agent's live status.
/// Always pairs color + icon + text label (never color alone) and never fabricates activity.
class AgentDockVisualStatus {
  final String label;
  final Color color;
  final IconData icon;
  final bool isRunning;
  final bool isPulsing;
  final AgenticTaskState freshState;

  const AgentDockVisualStatus({
    required this.label,
    required this.color,
    required this.icon,
    required this.isRunning,
    required this.isPulsing,
    required this.freshState,
  });
}

/// Resolves an honest, accessibility-safe visual status from [DetectedIdeStatus].
AgentDockVisualStatus resolveAgentDockStatus(
  DetectedIdeStatus? status, {
  required bool listLoaded,
  DateTime? now,
}) {
  if (status == null) {
    return AgentDockVisualStatus(
      label: listLoaded ? 'Not Running' : 'Unknown',
      color: OrbitTokens.statusIdle,
      icon: listLoaded ? Icons.power_settings_new_outlined : Icons.help_outline,
      isRunning: false,
      isPulsing: false,
      freshState: AgenticTaskState.unknown,
    );
  }

  if (!status.isRunning) {
    return const AgentDockVisualStatus(
      label: 'Not Running',
      color: OrbitTokens.statusIdle,
      icon: Icons.power_settings_new_outlined,
      isRunning: false,
      isPulsing: false,
      freshState: AgenticTaskState.unknown,
    );
  }

  final freshState = status.isStale
      ? AgenticTaskState.unknown
      : DetectedIdeStatus.resolveFreshState(
          status.state,
          status.updatedAt,
          now: now,
        );

  return switch (freshState) {
    AgenticTaskState.working => const AgentDockVisualStatus(
        label: 'Working',
        color: OrbitTokens.statusWorking,
        icon: Icons.bolt_rounded,
        isRunning: true,
        isPulsing: true,
        freshState: AgenticTaskState.working,
      ),
    AgenticTaskState.awaitingApproval => const AgentDockVisualStatus(
        label: 'Awaiting Approval',
        color: OrbitTokens.statusPaused,
        icon: Icons.shield_outlined,
        isRunning: true,
        isPulsing: true,
        freshState: AgenticTaskState.awaitingApproval,
      ),
    AgenticTaskState.idle => const AgentDockVisualStatus(
        label: 'Idle',
        color: OrbitTokens.statusIdle,
        icon: Icons.pause_circle_outline,
        isRunning: true,
        isPulsing: false,
        freshState: AgenticTaskState.idle,
      ),
    AgenticTaskState.done => const AgentDockVisualStatus(
        label: 'Done',
        color: OrbitTokens.statusDone,
        icon: Icons.check_circle_outline,
        isRunning: true,
        isPulsing: false,
        freshState: AgenticTaskState.done,
      ),
    AgenticTaskState.error => const AgentDockVisualStatus(
        label: 'Error',
        color: OrbitTokens.statusError,
        icon: Icons.error_outline,
        isRunning: true,
        isPulsing: false,
        freshState: AgenticTaskState.error,
      ),
    AgenticTaskState.unknown => const AgentDockVisualStatus(
        label: 'Running · Unknown',
        color: OrbitTokens.statusUnknown,
        icon: Icons.help_outline,
        isRunning: true,
        isPulsing: false,
        freshState: AgenticTaskState.unknown,
      ),
  };
}

/// Interactive 3D-perspective dock displaying Antigravity, Claude, and ChatGPT
/// with custom 3D-shaded holographic geometric avatars and honest status indicators.
class AgentStatus3DDock extends StatefulWidget {
  final List<DetectedIdeStatus>? ides;
  final bool reducedMotion;
  final ValueChanged<AgentDockDescriptor>? onAgentTap;
  final DateTime? now;

  const AgentStatus3DDock({
    super.key,
    required this.ides,
    this.reducedMotion = false,
    this.onAgentTap,
    this.now,
  });

  @override
  State<AgentStatus3DDock> createState() => _AgentStatus3DDockState();
}

class _AgentStatus3DDockState extends State<AgentStatus3DDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ambientController;

  @override
  void initState() {
    super.initState();
    _ambientController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (!widget.reducedMotion) {
      _ambientController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant AgentStatus3DDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reducedMotion != oldWidget.reducedMotion) {
      if (widget.reducedMotion) {
        _ambientController.stop();
      } else if (!_ambientController.isAnimating) {
        _ambientController.repeat();
      }
    }
  }

  @override
  void dispose() {
    _ambientController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sysReducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveReducedMotion = widget.reducedMotion || sysReducedMotion;
    final ides = widget.ides;
    final bySource = <String, DetectedIdeStatus>{
      if (ides != null)
        for (final ide in ides) ide.source: ide,
    };

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        const gap = 8.0;
        final isCompact = maxW < 290;

        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < kDefaultAgentDockDescriptors.length; i++) ...[
                if (i > 0) const SizedBox(height: gap),
                _Agent3DCard(
                  descriptor: kDefaultAgentDockDescriptors[i],
                  status: resolveAgentDockStatus(
                    bySource[kDefaultAgentDockDescriptors[i].source],
                    listLoaded: ides != null,
                    now: widget.now,
                  ),
                  rawStatus: bySource[kDefaultAgentDockDescriptors[i].source],
                  ambient: _ambientController,
                  reducedMotion: effectiveReducedMotion,
                  compactHorizontal: true,
                  onTap: widget.onAgentTap == null
                      ? null
                      : () => widget.onAgentTap!(kDefaultAgentDockDescriptors[i]),
                ),
              ],
            ],
          );
        }

        return Row(
          children: [
            for (var i = 0; i < kDefaultAgentDockDescriptors.length; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              Expanded(
                child: _Agent3DCard(
                  descriptor: kDefaultAgentDockDescriptors[i],
                  status: resolveAgentDockStatus(
                    bySource[kDefaultAgentDockDescriptors[i].source],
                    listLoaded: ides != null,
                    now: widget.now,
                  ),
                  rawStatus: bySource[kDefaultAgentDockDescriptors[i].source],
                  ambient: _ambientController,
                  reducedMotion: effectiveReducedMotion,
                  compactHorizontal: false,
                  onTap: widget.onAgentTap == null
                      ? null
                      : () => widget.onAgentTap!(kDefaultAgentDockDescriptors[i]),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Agent3DCard extends StatefulWidget {
  final AgentDockDescriptor descriptor;
  final AgentDockVisualStatus status;
  final DetectedIdeStatus? rawStatus;
  final Animation<double> ambient;
  final bool reducedMotion;
  final bool compactHorizontal;
  final VoidCallback? onTap;

  const _Agent3DCard({
    required this.descriptor,
    required this.status,
    required this.rawStatus,
    required this.ambient,
    required this.reducedMotion,
    required this.compactHorizontal,
    this.onTap,
  });

  @override
  State<_Agent3DCard> createState() => _Agent3DCardState();
}

class _Agent3DCardState extends State<_Agent3DCard> {
  Offset _tilt = Offset.zero;
  bool _hovered = false;

  void _updateHover(PointerEvent event, Size size) {
    if (widget.reducedMotion || size.width <= 0 || size.height <= 0) return;
    final dx = ((event.localPosition.dx / size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final dy = ((event.localPosition.dy / size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    setState(() {
      _hovered = true;
      _tilt = Offset(dx, dy);
    });
  }

  void _clearHover() {
    if (!_hovered && _tilt == Offset.zero) return;
    setState(() {
      _hovered = false;
      _tilt = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    final desc = widget.descriptor;
    final st = widget.status;
    final raw = widget.rawStatus;
    final isSwarmActive = raw != null &&
        raw.isRunning &&
        raw.swarmState != null &&
        DetectedIdeStatus.resolveFreshState(
              raw.swarmState!,
              raw.updatedAt,
            ) ==
            AgenticTaskState.working;

    final maxTiltRad = widget.reducedMotion ? 0.0 : 0.16;
    final rx = -_tilt.dy * maxTiltRad;
    final ry = _tilt.dx * maxTiltRad;
    final scale = (_hovered && !widget.reducedMotion) ? 1.03 : 1.0;

    final transform = Matrix4.identity()
      ..setEntry(3, 2, 0.0018)
      ..rotateX(rx)
      ..rotateY(ry)
      ..scaleByDouble(scale, scale, 1.0, 1.0);

    final borderColor = _hovered
        ? desc.accentColor.withValues(alpha: 0.55)
        : st.isRunning
            ? st.color.withValues(alpha: 0.34)
            : OrbitTokens.borderHairline;

    final bgTop = _hovered
        ? desc.accentColor.withValues(alpha: 0.14)
        : st.isRunning
            ? st.color.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.025);

    final avatarSize = widget.compactHorizontal ? 38.0 : 48.0;

    final avatarWidget = RepaintBoundary(
      child: SizedBox(
        width: avatarSize,
        height: avatarSize,
        child: AnimatedBuilder(
          animation: widget.ambient,
          builder: (context, _) {
            final phase = widget.reducedMotion ? 0.0 : widget.ambient.value;
            final pulse = (widget.reducedMotion || !st.isPulsing)
                ? 0.0
                : (0.5 + 0.5 * math.sin(phase * math.pi * 8));
            return CustomPaint(
              painter: _HolographicAvatarPainter(
                kind: desc.avatarKind,
                accentColor: desc.accentColor,
                statusColor: st.color,
                isRunning: st.isRunning,
                isPulsing: st.isPulsing,
                rotation: phase * math.pi * 2,
                pulse: pulse,
                hovered: _hovered,
              ),
            );
          },
        ),
      ),
    );

    final statusPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: st.color.withValues(alpha: st.isRunning ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(
          color: st.color.withValues(alpha: st.isRunning ? 0.42 : 0.24),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(st.icon, size: 10, color: st.color),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              st.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: st.isRunning
                    ? OrbitTokens.textPrimary
                    : OrbitTokens.textSecondary,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    );

    final titleText = Text(
      desc.displayName,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: OrbitTokens.textPrimary,
        letterSpacing: -0.1,
      ),
    );

    final cardContent = widget.compactHorizontal
        ? Row(
            children: [
              avatarWidget,
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    titleText,
                    const SizedBox(height: 3),
                    statusPill,
                  ],
                ),
              ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  avatarWidget,
                  if (isSwarmActive)
                    Positioned(
                      right: -4,
                      top: -2,
                      child: Tooltip(
                        message: '/swarm working',
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: OrbitTokens.statusWorking,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: OrbitTokens.bgElevated,
                              width: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              titleText,
              const SizedBox(height: 4),
              statusPill,
            ],
          );

    return Semantics(
      label: '${desc.displayName}: ${st.label}',
      button: widget.onTap != null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return MouseRegion(
            cursor: widget.onTap != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (e) => _updateHover(e, Size(constraints.maxWidth, 108)),
            onHover: (e) => _updateHover(e, Size(constraints.maxWidth, 108)),
            onExit: (_) => _clearHover(),
            child: GestureDetector(
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: OrbitTokens.effectiveDuration(
                  OrbitTokens.motionFast,
                  reducedMotion: widget.reducedMotion,
                ),
                curve: OrbitTokens.curveStandard,
                transform: transform,
                transformAlignment: Alignment.center,
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compactHorizontal ? 8 : 6,
                  vertical: widget.compactHorizontal ? 6 : 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                  border: Border.all(color: borderColor),
                  gradient: LinearGradient(
                    begin: Alignment(
                      _hovered ? _tilt.dx * 0.6 : -0.6,
                      _hovered ? _tilt.dy * 0.6 : -0.9,
                    ),
                    end: const Alignment(0.8, 1.0),
                    colors: [
                      bgTop,
                      OrbitTokens.bgElevated.withValues(alpha: 0.72),
                    ],
                  ),
                  boxShadow: _hovered && !widget.reducedMotion
                      ? [
                          BoxShadow(
                            color: desc.accentColor.withValues(alpha: 0.16),
                            blurRadius: 12,
                            offset: Offset(-_tilt.dx * 4, 4),
                          ),
                        ]
                      : null,
                ),
                child: cardContent,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Vec3 {
  final double x;
  final double y;
  final double z;

  const _Vec3(this.x, this.y, this.z);

  _Vec3 rotateX(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    return _Vec3(x, y * c - z * s, y * s + z * c);
  }

  _Vec3 rotateY(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    return _Vec3(x * c + z * s, y, -x * s + z * c);
  }

  _Vec3 sub(_Vec3 o) => _Vec3(x - o.x, y - o.y, z - o.z);

  _Vec3 cross(_Vec3 o) => _Vec3(
        y * o.z - z * o.y,
        z * o.x - x * o.z,
        x * o.y - y * o.x,
      );

  double dot(_Vec3 o) => x * o.x + y * o.y + z * o.z;

  _Vec3 normalized() {
    final len = math.sqrt(x * x + y * y + z * z);
    if (len < 1e-6) return const _Vec3(0, 0, 1);
    return _Vec3(x / len, y / len, z / len);
  }
}

class _HolographicAvatarPainter extends CustomPainter {
  final AgentAvatarKind kind;
  final Color accentColor;
  final Color statusColor;
  final bool isRunning;
  final bool isPulsing;
  final double rotation;
  final double pulse;
  final bool hovered;

  const _HolographicAvatarPainter({
    required this.kind,
    required this.accentColor,
    required this.statusColor,
    required this.isRunning,
    required this.isPulsing,
    required this.rotation,
    required this.pulse,
    required this.hovered,
  });

  static final _lightDir = const _Vec3(-0.45, -0.7, 0.8).normalized();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.36;
    final tint = isRunning ? accentColor : OrbitTokens.statusIdle;
    final glowColor = isRunning ? statusColor : OrbitTokens.statusIdle;

    // Ambient holographic halo behind the 3D object
    final haloRadius = r * (1.28 + pulse * 0.24 + (hovered ? 0.10 : 0.0));
    final haloAlpha = isRunning ? (0.16 + pulse * 0.14 + (hovered ? 0.08 : 0.0)) : 0.06;
    canvas.drawCircle(
      center,
      haloRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            glowColor.withValues(alpha: haloAlpha),
            tint.withValues(alpha: haloAlpha * 0.35),
            Colors.transparent,
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: haloRadius)),
    );

    // Soft floating ground reflection shadow
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(center.dx, center.dy + r * 1.15),
        width: r * 1.1,
        height: r * 0.22,
      ),
      Paint()..color = glowColor.withValues(alpha: isRunning ? 0.16 : 0.07),
    );

    switch (kind) {
      case AgentAvatarKind.octahedron:
        _paintOctahedron(canvas, center, r, tint, glowColor);
      case AgentAvatarKind.prism:
        _paintPrism(canvas, center, r, tint, glowColor);
      case AgentAvatarKind.orbital:
        _paintOrbital(canvas, center, r, tint, glowColor);
    }
  }

  Offset _project(_Vec3 v, Offset center, double r) {
    const camDist = 3.4;
    final factor = camDist / (camDist - v.z);
    return Offset(
      center.dx + v.x * r * factor,
      center.dy + v.y * r * factor,
    );
  }

  void _paintMesh(
    Canvas canvas,
    Offset center,
    double r,
    List<_Vec3> vertices,
    List<List<int>> faces,
    Color baseColor,
    Color rimColor,
  ) {
    final rotY = rotation + (hovered ? 0.25 : 0.0);
    const rotX = 0.42;
    final transformed = [
      for (final v in vertices) v.rotateY(rotY).rotateX(rotX),
    ];

    final sortedFaces = faces
        .map((face) {
          final avgZ = face.fold<double>(0.0, (acc, idx) => acc + transformed[idx].z) /
              face.length;
          return (face: face, avgZ: avgZ);
        })
        .toList()
      ..sort((a, b) => a.avgZ.compareTo(b.avgZ));

    final edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeJoin = StrokeJoin.round
      ..color = rimColor.withValues(alpha: isRunning ? 0.72 : 0.34);

    for (final entry in sortedFaces) {
      final f = entry.face;
      final a = transformed[f[0]];
      final b = transformed[f[1]];
      final c = transformed[f[2]];
      final normal = b.sub(a).cross(c.sub(a)).normalized();
      final diffuse = normal.dot(_lightDir).abs().clamp(0.18, 1.0);

      final path = Path();
      final p0 = _project(transformed[f[0]], center, r);
      path.moveTo(p0.dx, p0.dy);
      for (var i = 1; i < f.length; i++) {
        final pi = _project(transformed[f[i]], center, r);
        path.lineTo(pi.dx, pi.dy);
      }
      path.close();

      final faceAlpha = isRunning ? (0.14 + diffuse * 0.40) : (0.08 + diffuse * 0.16);
      final shaded = Color.lerp(
        baseColor.withValues(alpha: faceAlpha),
        Colors.white.withValues(alpha: isRunning ? faceAlpha * 0.85 : faceAlpha * 0.4),
        (diffuse - 0.5).clamp(0.0, 0.5),
      )!;

      canvas.drawPath(path, Paint()..color = shaded);
      canvas.drawPath(path, edgePaint);
    }
  }

  void _paintOctahedron(
    Canvas canvas,
    Offset center,
    double r,
    Color tint,
    Color glowColor,
  ) {
    const verts = [
      _Vec3(0, -1.12, 0),
      _Vec3(0.95, 0, 0),
      _Vec3(0, 0, 0.95),
      _Vec3(-0.95, 0, 0),
      _Vec3(0, 0, -0.95),
      _Vec3(0, 1.12, 0),
    ];
    const faces = [
      [0, 1, 2],
      [0, 2, 3],
      [0, 3, 4],
      [0, 4, 1],
      [5, 2, 1],
      [5, 3, 2],
      [5, 4, 3],
      [5, 1, 4],
    ];
    _paintMesh(canvas, center, r, verts, faces, tint, glowColor);

    // Inner glowing holographic core
    canvas.drawCircle(
      center,
      r * (0.20 + pulse * 0.08),
      Paint()
        ..color = (isRunning ? Colors.white : glowColor)
            .withValues(alpha: isRunning ? (0.72 + pulse * 0.22) : 0.25),
    );
  }

  void _paintPrism(
    Canvas canvas,
    Offset center,
    double r,
    Color tint,
    Color glowColor,
  ) {
    final verts = <_Vec3>[];
    const sides = 6;
    const rad = 0.78;
    const halfH = 0.82;
    for (var i = 0; i < sides; i++) {
      final a = (i * 2 * math.pi) / sides;
      verts.add(_Vec3(math.cos(a) * rad, -halfH * 0.55, math.sin(a) * rad));
    }
    for (var i = 0; i < sides; i++) {
      final a = (i * 2 * math.pi) / sides + math.pi / sides;
      verts.add(_Vec3(math.cos(a) * rad * 0.92, halfH * 0.55, math.sin(a) * rad * 0.92));
    }
    verts.add(const _Vec3(0, -1.08, 0)); // 12 top apex
    verts.add(const _Vec3(0, 1.08, 0)); // 13 bottom apex

    final faces = <List<int>>[];
    for (var i = 0; i < sides; i++) {
      final next = (i + 1) % sides;
      faces.add([12, i, next]);
      faces.add([i, sides + i, next]);
      faces.add([next, sides + i, sides + next]);
      faces.add([13, sides + next, sides + i]);
    }
    _paintMesh(canvas, center, r, verts, faces, tint, glowColor);
  }

  void _paintOrbital(
    Canvas canvas,
    Offset center,
    double r,
    Color tint,
    Color glowColor,
  ) {
    // Helper to draw half of a tilted orbital ring
    void drawRingHalf({required bool front, required double tiltX, required double phase}) {
      final path = Path();
      const segs = 32;
      final rx = r * 1.12;
      final ry = r * 0.36;
      final start = front ? 0 : segs ~/ 2;
      final end = front ? segs ~/ 2 : segs;
      for (var i = start; i <= end; i++) {
        final t = (i / segs) * math.pi * 2;
        final x = math.cos(t) * rx;
        final y = math.sin(t) * ry;
        final ct = math.cos(tiltX);
        final st = math.sin(tiltX);
        final px = center.dx + x * ct - y * st;
        final py = center.dy + x * st + y * ct;
        if (i == start) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = front ? 1.5 : 1.0
          ..color = glowColor.withValues(
            alpha: isRunning ? (front ? 0.80 : 0.28) : (front ? 0.32 : 0.14),
          ),
      );

      // Orbiting satellite node on front/back half
      final nodeAngle = (rotation + phase) % (math.pi * 2);
      final isNodeFront = nodeAngle <= math.pi;
      if (isNodeFront == front) {
        final x = math.cos(nodeAngle) * rx;
        final y = math.sin(nodeAngle) * ry;
        final ct = math.cos(tiltX);
        final st = math.sin(tiltX);
        final nodePos = Offset(
          center.dx + x * ct - y * st,
          center.dy + x * st + y * ct,
        );
        canvas.drawCircle(
          nodePos,
          front ? 2.4 : 1.8,
          Paint()..color = isRunning ? Colors.white : OrbitTokens.statusIdle,
        );
      }
    }

    // Back halves of both orbital rings
    drawRingHalf(front: false, tiltX: -0.45, phase: 0.4);
    drawRingHalf(front: false, tiltX: 0.55, phase: 2.8);

    // 3D-shaded central sphere
    final sphereR = r * (0.62 + pulse * 0.04);
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.35),
          radius: 0.95,
          colors: [
            Colors.white.withValues(alpha: isRunning ? 0.88 : 0.32),
            tint.withValues(alpha: isRunning ? 0.85 : 0.36),
            Color.lerp(tint, Colors.black, 0.65)!
                .withValues(alpha: isRunning ? 0.92 : 0.55),
          ],
          stops: const [0.0, 0.42, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: sphereR)),
    );
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = glowColor.withValues(alpha: isRunning ? 0.55 : 0.22),
    );

    // Front halves of both orbital rings
    drawRingHalf(front: true, tiltX: -0.45, phase: 0.4);
    drawRingHalf(front: true, tiltX: 0.55, phase: 2.8);
  }

  @override
  bool shouldRepaint(covariant _HolographicAvatarPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.statusColor != statusColor ||
      oldDelegate.isRunning != isRunning ||
      oldDelegate.isPulsing != isPulsing ||
      oldDelegate.rotation != rotation ||
      oldDelegate.pulse != pulse ||
      oldDelegate.hovered != hovered;
}
