import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_backdrop.dart';
import '../../core/theme/orbit_glass.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../settings/settings_dialog.dart';

/// Intentional, user-launched Orbit Full-Screen Mode workspace (design.md §4/§6, docs/04 §4).
/// Distinct from hiding the top-edge overlay over third-party fullscreen apps/games.
class FullscreenWorkspace extends ConsumerStatefulWidget {
  final bool animateBackdrop;
  final VoidCallback onExit;

  const FullscreenWorkspace({
    super.key,
    required this.animateBackdrop,
    required this.onExit,
  });

  @override
  ConsumerState<FullscreenWorkspace> createState() => _FullscreenWorkspaceState();
}

class _FullscreenWorkspaceState extends ConsumerState<FullscreenWorkspace> {
  static const int _initialSeconds = 25 * 60;
  int _remainingSeconds = _initialSeconds;
  bool _running = false;
  Timer? _timer;
  String? _feedback;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleTimer() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remainingSeconds <= 1) {
        _timer?.cancel();
        setState(() {
          _remainingSeconds = 0;
          _running = false;
        });
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  void _resetTimer() {
    _timer?.cancel();
    setState(() {
      _running = false;
      _remainingSeconds = _initialSeconds;
    });
  }

  void _showFeedback(String msg) {
    if (!mounted) return;
    setState(() => _feedback = msg);
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (mounted && _feedback == msg) {
        setState(() => _feedback = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final powerAsync = ref.watch(powerStatusProvider);
    final idesAsync = ref.watch(detectedIdesProvider);
    final vdAsync = ref.watch(virtualDesktopStateProvider);
    final faAsync = ref.watch(focusAssistStateProvider);
    final a11y = ref.watch(accessibilityOverridesProvider);
    final tasks = ref.watch(tasksProvider);
    final snapPresets = ref.watch(windowSnapPresetsProvider);

    final power = powerAsync.value;
    final onBattery = power != null && power.isAvailable && !power.isOnAc;
    final lowBattery = onBattery && (power.batteryPercent ?? 100) <= 20;
    final highContrast = a11y.highContrast || (MediaQuery.maybeHighContrastOf(context) ?? false);
    final reducedMotion = a11y.reducedMotion || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    final mins = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_remainingSeconds % 60).toString().padLeft(2, '0');
    final progress = _remainingSeconds / _initialSeconds;

    final wallpaperBadge = switch (power) {
      null => ('Live Wallpaper · Power Unknown', OrbitStatusTone.unknown),
      PowerStatus(isAvailable: false) => ('Live Wallpaper · Power Unknown', OrbitStatusTone.unknown),
      PowerStatus(isOnAc: true) => ('Live Wallpaper · Active (AC)', OrbitStatusTone.done),
      _ when lowBattery => ('Paused — Low Battery', OrbitStatusTone.paused),
      _ => ('Paused — On Battery', OrbitStatusTone.paused),
    };

    final focusAssistLabel = switch (faAsync.value) {
      FocusAssistState(status: NativeCapabilityStatus.available, mode: final m) =>
        'DND: ${m.name}',
      _ => 'DND · Unavailable',
    };

    return Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onExit();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: OrbitTokens.bgCanvas,
        body: Stack(
          children: [
            Positioned.fill(
              child: OrbitBackdrop(
                animate: widget.animateBackdrop,
                onBattery: onBattery,
                reducedMotion: reducedMotion,
                intensity: highContrast ? 0.0 : 0.9,
              ),
            ),
            if (!highContrast)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: OrbitTokens.bgCanvas.withValues(alpha: 0.30),
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(OrbitTokens.spaceLg),
                child: Column(
                  children: [
                    // Minimal top frosted header (Exit button always pinned visible on right)
                    OrbitGlassSurface(
                      borderRadius: OrbitTokens.radiusPill,
                      onBattery: onBattery,
                      lowBattery: lowBattery,
                      highContrast: highContrast,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: OrbitTokens.accentPrimary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Text('Full-Screen Mode', style: OrbitTokens.typeCompact),
                                  const SizedBox(width: 12),
                                  _StatusPill(
                                    tone: wallpaperBadge.$2,
                                    label: wallpaperBadge.$1,
                                  ),
                                  const SizedBox(width: 8),
                                  _StatusPill(
                                    tone: faAsync.value?.status == NativeCapabilityStatus.available
                                        ? OrbitStatusTone.working
                                        : OrbitStatusTone.unknown,
                                    label: focusAssistLabel,
                                  ),
                                  const SizedBox(width: 12),
                                  // Virtual desktop switcher (honest unavailable feedback)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (var i = 1; i <= 3; i++)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 4),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
                                            onTap: () async {
                                              final status = await ref
                                                  .read(nativeBridgeProvider)
                                                  .switchVirtualDesktop(i - 1);
                                              if (status != NativeCapabilityStatus.available) {
                                                _showFeedback(
                                                  'Virtual desktop switch unavailable on this build',
                                                );
                                              }
                                            },
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: vdAsync.value?.currentIndex == i - 1
                                                    ? OrbitTokens.accentSubtle
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(OrbitTokens.radiusXs),
                                                border: Border.all(
                                                  color: OrbitTokens.borderHairline,
                                                ),
                                              ),
                                              child: Text(
                                                '$i',
                                                style: OrbitTokens.tabularStyle(
                                                  fontSize: 11,
                                                  color: OrbitTokens.textPrimary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    tooltip: 'Voice control (requires confirmation)',
                                    icon: const Icon(Icons.mic_none, size: 18),
                                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                    padding: EdgeInsets.zero,
                                    onPressed: () async {
                                      final mic = await ref
                                          .read(nativeBridgeProvider)
                                          .checkMicrophoneAvailability();
                                      _showFeedback(
                                        mic == MicCaptureState.idle
                                            ? 'Voice ready — confirmation required before dispatch'
                                            : 'Voice unavailable ($mic)',
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Settings & Account',
                            icon: const Icon(Icons.settings_outlined, size: 18),
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                            onPressed: () => showDialog(
                              context: context,
                              builder: (_) => const SettingsDialog(),
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            onPressed: widget.onExit,
                            icon: const Icon(Icons.fullscreen_exit, size: 16),
                            label: const Text(
                              'Exit Full-Screen · Esc',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_feedback != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _StatusPill(
                          tone: OrbitStatusTone.paused,
                          label: _feedback!,
                        ),
                      ),

                    // Center hero JetBrains Mono tabular Focus Timer with clean spacing
                    Expanded(
                      child: Center(
                        child: SizedBox(
                          width: 280,
                          height: 280,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              CustomPaint(
                                size: const Size(260, 260),
                                painter: _TimerRingPainter(
                                  progress: progress,
                                  trackColor: OrbitTokens.borderHairline,
                                  activeColor: highContrast
                                      ? Colors.white
                                      : OrbitTokens.accentPrimary,
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'FOCUS SESSION',
                                      style: OrbitTokens.typeMicro,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      '$mins:$secs',
                                      style: OrbitTokens.tabularStyle(
                                        fontSize: 44,
                                        fontWeight: FontWeight.w500,
                                        letterSpacing: -1.0,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        FilledButton.tonal(
                                          onPressed: _toggleTimer,
                                          child: Text(_running ? 'Pause' : 'Start'),
                                        ),
                                        const SizedBox(width: 8),
                                        TextButton(
                                          onPressed: _resetTimer,
                                          child: const Text('Reset'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Bottom frosted glass dock
                    SizedBox(
                      height: 168,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _DockCard(
                            title: 'AGENTIC MODE',
                            onBattery: onBattery,
                            lowBattery: lowBattery,
                            highContrast: highContrast,
                            child: _buildAgenticSummary(idesAsync.value),
                          ),
                          const SizedBox(width: 12),
                          _DockCard(
                            title: 'DEV SNAPSHOT · LOCAL-ONLY',
                            onBattery: onBattery,
                            lowBattery: lowBattery,
                            highContrast: highContrast,
                            child: const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _StatusPill(
                                  tone: OrbitStatusTone.idle,
                                  label: 'Git: Opt-in folder not selected',
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'Loopback ports & clipboard transforms stay local-only.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: OrbitTokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _DockCard(
                            title: 'AMBIENT & MEDIA',
                            onBattery: onBattery,
                            lowBattery: lowBattery,
                            highContrast: highContrast,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Previous',
                                      icon: const Icon(Icons.skip_previous, size: 18),
                                      onPressed: () => ref
                                          .read(nativeBridgeProvider)
                                          .sendMediaAction(MediaControlAction.previous),
                                    ),
                                    IconButton(
                                      tooltip: 'Play / Pause',
                                      icon: const Icon(Icons.play_arrow, size: 20),
                                      onPressed: () => ref
                                          .read(nativeBridgeProvider)
                                          .sendMediaAction(MediaControlAction.playPause),
                                    ),
                                    IconButton(
                                      tooltip: 'Next',
                                      icon: const Icon(Icons.skip_next, size: 18),
                                      onPressed: () => ref
                                          .read(nativeBridgeProvider)
                                          .sendMediaAction(MediaControlAction.next),
                                    ),
                                  ],
                                ),
                                const Text(
                                  'Ambient mixer ready (local assets only)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: OrbitTokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          _DockCard(
                            title: 'TASKS & SNAP PRESETS',
                            onBattery: onBattery,
                            lowBattery: lowBattery,
                            highContrast: highContrast,
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    tasks.isEmpty
                                        ? 'No pending tasks'
                                        : '${tasks.where((t) => t['status'] != 'done').length} task(s) remaining',
                                    style: OrbitTokens.typeCompact,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (final preset in snapPresets.take(3))
                                        ActionChip(
                                          label: Text(
                                            preset.name,
                                            style: const TextStyle(fontSize: 10),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () async {
                                            final res = await ref
                                                .read(nativeBridgeProvider)
                                                .applyWindowSnapPreset(preset);
                                            _showFeedback(
                                              res.status == NativeCapabilityStatus.available
                                                  ? 'Applied ${preset.name}'
                                                  : 'Snap unavailable (${res.status.name})',
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAgenticSummary(List<DetectedIdeStatus>? ides) {
    if (ides == null || ides.isEmpty) {
      return const Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _StatusPill(tone: OrbitStatusTone.unknown, label: 'Antigravity · Unknown'),
          _StatusPill(tone: OrbitStatusTone.unknown, label: 'Claude Code · Unknown'),
          _StatusPill(tone: OrbitStatusTone.unknown, label: '/swarm · Unknown'),
        ],
      );
    }

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final ide in ides) ...[
          _StatusPill(
            tone: _toneForAgenticState(ide.state),
            label: '${ide.source} · ${_labelForAgenticState(ide.state)}',
          ),
          if (ide.swarmState != null)
            _StatusPill(
              tone: _toneForAgenticState(ide.swarmState!),
              label: '/swarm · ${_labelForAgenticState(ide.swarmState!)}',
            ),
        ],
      ],
    );
  }
}

class _DockCard extends StatelessWidget {
  final String title;
  final Widget child;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;

  const _DockCard({
    required this.title,
    required this.child,
    required this.onBattery,
    required this.lowBattery,
    required this.highContrast,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      child: RepaintBoundary(
        child: OrbitGlassSurface(
          borderRadius: OrbitTokens.radiusMd,
          onBattery: onBattery,
          lowBattery: lowBattery,
          highContrast: highContrast,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: OrbitTokens.typeMicro),
              const SizedBox(height: 8),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final OrbitStatusTone tone;
  final String label;

  const _StatusPill({required this.tone, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tone.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(color: tone.color.withValues(alpha: 0.36)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(tone.icon, size: 12, color: tone.color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: OrbitTokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimerRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color activeColor;

  const _TimerRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = trackColor;

    final activePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = activeColor;

    canvas.drawCircle(center, radius, trackPaint);
    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      activePaint,
    );
  }

  @override
  bool shouldRepaint(covariant _TimerRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}

OrbitStatusTone _toneForAgenticState(AgenticTaskState state) => switch (state) {
      AgenticTaskState.working => OrbitStatusTone.working,
      AgenticTaskState.done => OrbitStatusTone.done,
      AgenticTaskState.idle => OrbitStatusTone.idle,
      AgenticTaskState.error => OrbitStatusTone.error,
      AgenticTaskState.unknown => OrbitStatusTone.unknown,
    };

String _labelForAgenticState(AgenticTaskState state) => switch (state) {
      AgenticTaskState.working => 'Working',
      AgenticTaskState.done => 'Done',
      AgenticTaskState.idle => 'Idle',
      AgenticTaskState.error => 'Error',
      AgenticTaskState.unknown => 'Unknown',
    };
