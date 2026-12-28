import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_backdrop.dart';
import '../../core/theme/orbit_glass.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/local_dev_probe.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../ai/action_approval_dialog.dart';
import '../ai/desktop_tools.dart';
import '../ai/gemini_service.dart';
import '../ambient_audio/ambient_mixer_widget.dart';
import '../dashboard/productivity_widgets.dart';
import '../dashboard/utility_widgets.dart';
import '../dev_utilities/dev_utilities_widgets.dart';
import '../settings/settings_dialog.dart';
import '../spotify/spotify_widget.dart';
import '../voice/gemini_audio_service.dart';
import '../voice/voice_control_sheet.dart';
import '../voice/voice_controller.dart';
import '../wallpaper/wallpaper_controller.dart';
import '../wallpaper/wallpaper_picker_sheet.dart';

/// Intentional, user-launched Orbit Full-Screen Mode workspace (design.md §4/§6, docs/04 §4).
/// Layered behind normal apps (`isAlwaysOnTop = false`, taskbar visible) so any app the user
/// clicks opens cleanly over Full-Screen Mode.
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
  final ValueNotifier<int> _remainingSeconds = ValueNotifier<int>(_initialSeconds);
  bool _running = false;
  Timer? _timer;
  String? _feedback;
  bool _restoredWallpaper = false;

  List<LocalPortEntry> _ports = const [];
  List<GitRepoEntry> _gitRepos = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _restoreWallpaperOnce();
      _refreshDevUtilities();
    });
  }

  Future<void> _restoreWallpaperOnce() async {
    if (_restoredWallpaper) return;
    _restoredWallpaper = true;
    final power = ref.read(powerStatusProvider).value ?? const PowerStatus.unavailable();
    await ref.read(wallpaperControllerProvider.notifier).restorePersisted(power: power);
  }

  void _refreshDevUtilities() {
    if (!mounted) return;
    final foundRepos = detectRecentEditorRepos();
    final map = {for (final r in _gitRepos) r.path.toLowerCase(): r};
    for (final path in foundRepos) {
      map[path.toLowerCase()] = readLocalGitRepoReadOnly(path);
    }
    setState(() {
      _ports = scanLoopbackListeningPorts();
      _gitRepos = map.values.toList();
    });
  }

  void _refreshPorts() {
    if (!mounted) return;
    setState(() => _ports = scanLoopbackListeningPorts());
  }

  void _detectEditorRepos() {
    final found = detectRecentEditorRepos();
    if (found.isEmpty) {
      _showFeedback('No recent local Git repositories detected');
      return;
    }
    setState(() {
      final map = {for (final r in _gitRepos) r.path.toLowerCase(): r};
      for (final path in found) {
        map[path.toLowerCase()] = readLocalGitRepoReadOnly(path);
      }
      _gitRepos = map.values.toList();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _remainingSeconds.dispose();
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
      if (_remainingSeconds.value <= 1) {
        _timer?.cancel();
        _remainingSeconds.value = 0;
        if (mounted) {
          setState(() => _running = false);
        }
      } else {
        _remainingSeconds.value--;
      }
    });
  }

  void _resetTimer() {
    _timer?.cancel();
    _remainingSeconds.value = _initialSeconds;
    setState(() => _running = false);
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

  Future<void> _openWallpaperPicker() async {
    await showDialog<void>(
      context: context,
      builder: (_) => const Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(24),
        child: WallpaperPickerSheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final powerAsync = ref.watch(powerStatusProvider);
    final idesAsync = ref.watch(detectedIdesProvider);
    final vdAsync = ref.watch(virtualDesktopStateProvider);
    final faAsync = ref.watch(focusAssistStateProvider);
    final a11y = ref.watch(accessibilityOverridesProvider);
    final snapPresets = ref.watch(windowSnapPresetsProvider);
    final wp = ref.watch(wallpaperControllerProvider);

    final power = powerAsync.value;
    final onBattery = power != null && power.isAvailable && !power.isOnAc;
    final lowBattery = onBattery && (power.batteryPercent ?? 100) <= 20;
    final highContrast = a11y.highContrast || (MediaQuery.maybeHighContrastOf(context) ?? false);
    final reducedMotion = a11y.reducedMotion || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    final wallpaperBadge = wp.hasImageWallpaper
        ? ('Wallpaper · Image Active', OrbitStatusTone.done)
        : wp.hasVideoWallpaper
            ? switch (wp.playbackState) {
                WallpaperPlaybackState.liveAc => ('Video · AC (No Decoder)', OrbitStatusTone.paused),
                WallpaperPlaybackState.pausedLowBattery => ('Video · Paused (Low Battery)', OrbitStatusTone.paused),
                WallpaperPlaybackState.pausedOnBattery => ('Video · Paused (Battery)', OrbitStatusTone.paused),
                WallpaperPlaybackState.pausedManual => ('Video · Paused', OrbitStatusTone.paused),
                _ => ('Video · Power Unknown', OrbitStatusTone.unknown),
              }
            : switch (power) {
                null => ('Backdrop · Power Unknown', OrbitStatusTone.unknown),
                PowerStatus(isAvailable: false) => ('Backdrop · Power Unknown', OrbitStatusTone.unknown),
                PowerStatus(isOnAc: true) => ('Backdrop · Active (AC)', OrbitStatusTone.done),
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
            // Background layer: live static image OR honest obsidian/Floating Paths fallback.
            if (wp.hasImageWallpaper && !highContrast)
              Positioned.fill(
                child: Image.file(
                  File(wp.selectedPath!),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => OrbitBackdrop(
                    animate: widget.animateBackdrop,
                    onBattery: onBattery,
                    reducedMotion: reducedMotion,
                    intensity: 0.9,
                  ),
                ),
              )
            else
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
                      color: OrbitTokens.bgCanvas.withValues(
                        alpha: wp.hasImageWallpaper ? 0.45 : 0.30,
                      ),
                    ),
                  ),
                ),
              ),

            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(OrbitTokens.spaceLg),
                child: Column(
                  children: [
                    // Top frosted header bar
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
                                      if (!context.mounted) return;
                                      await showDialog<void>(
                                        context: context,
                                        builder: (_) => Dialog(
                                          backgroundColor: Colors.transparent,
                                          insetPadding: const EdgeInsets.all(24),
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(maxWidth: 480),
                                            child: _LiveVoiceDialog(
                                              hostContext: context,
                                              onFeedback: _showFeedback,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          OutlinedButton.icon(
                            key: const ValueKey('fullscreen-wallpaper-button'),
                            onPressed: _openWallpaperPicker,
                            icon: const Icon(Icons.wallpaper_outlined, size: 15),
                            label: const Text(
                              'Wallpaper',
                              style: TextStyle(fontSize: 12),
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

                    // Honest video decoder disclosure banner when a video file is selected
                    if (wp.hasVideoWallpaper)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _StatusPill(
                          tone: OrbitStatusTone.paused,
                          label: WallpaperController.videoPlaybackUnavailableNotice,
                        ),
                      ),

                    if (_feedback != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _StatusPill(
                          tone: OrbitStatusTone.paused,
                          label: _feedback!,
                        ),
                      ),

                    const SizedBox(height: OrbitTokens.spaceMd),

                    // Full responsive widget workspace grid
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth;
                          final cols = width >= 1180
                              ? 3
                              : width >= 760
                                  ? 2
                                  : 1;
                          const gap = 12.0;
                          final cardWidth = (width - (gap * (cols - 1))) / cols;

                          final cards = <Widget>[
                            _WorkspaceCard(
                              title: 'FOCUS TIMER',
                              icon: Icons.timer_outlined,
                              height: 290,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: _buildFocusTimer(),
                            ),
                            _WorkspaceCard(
                              title: 'SYSTEM · CPU / RAM / GPU',
                              icon: Icons.speed_outlined,
                              height: 290,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: const SingleChildScrollView(
                                child: SystemMediaWidget(),
                              ),
                            ),
                            _WorkspaceCard(
                              title: 'SPOTIFY / SMTC',
                              icon: Icons.music_note_outlined,
                              height: 290,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: const SingleChildScrollView(
                                child: SpotifyWidget(),
                              ),
                            ),
                            _WorkspaceCard(
                              title: 'TASKS',
                              icon: Icons.checklist_outlined,
                              height: 270,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: const TasksWidget(),
                            ),
                            _WorkspaceCard(
                              title: 'NOTES',
                              icon: Icons.note_alt_outlined,
                              height: 270,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: const NotesWidget(),
                            ),
                            _WorkspaceCard(
                              title: 'LOCALHOST PORTS',
                              icon: Icons.lan_outlined,
                              height: 270,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              trailing: IconButton(
                                tooltip: 'Refresh localhost ports',
                                icon: const Icon(Icons.refresh, size: 15),
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                padding: EdgeInsets.zero,
                                onPressed: _refreshPorts,
                              ),
                              child: SingleChildScrollView(
                                child: LocalhostPortMonitorWidget(
                                  entries: _ports,
                                  onCopyUrl: (url) =>
                                      Clipboard.setData(ClipboardData(text: url)),
                                ),
                              ),
                            ),
                            _WorkspaceCard(
                              title: 'LOCAL GIT STATUS',
                              icon: Icons.source_outlined,
                              height: 250,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              trailing: TextButton(
                                onPressed: _detectEditorRepos,
                                child: const Text('Detect', style: TextStyle(fontSize: 11)),
                              ),
                              child: SingleChildScrollView(
                                child: GitRepoStatusWidget(optedInRepos: _gitRepos),
                              ),
                            ),
                            _WorkspaceCard(
                              title: 'AGENTIC MODE & SNAP PRESETS',
                              icon: Icons.hub_outlined,
                              height: 250,
                              onBattery: onBattery,
                              lowBattery: lowBattery,
                              highContrast: highContrast,
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildAgenticSummary(idesAsync.value),
                                    const SizedBox(height: 12),
                                    const Text('WINDOW SNAP PRESETS', style: OrbitTokens.typeMicro),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final preset in snapPresets.take(4))
                                          ActionChip(
                                            label: Text(
                                              preset.name,
                                              style: const TextStyle(fontSize: 11),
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
                          ];

                          return SingleChildScrollView(
                            child: Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (final card in cards)
                                  SizedBox(width: cardWidth, child: card),
                              ],
                            ),
                          );
                        },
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

  Widget _buildFocusTimer() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 170,
            height: 170,
            child: ValueListenableBuilder<int>(
              valueListenable: _remainingSeconds,
              builder: (context, remainingSeconds, _) {
                final mins = (remainingSeconds ~/ 60).toString().padLeft(2, '0');
                final secs = (remainingSeconds % 60).toString().padLeft(2, '0');
                final progress = remainingSeconds / _initialSeconds;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(164, 164),
                      painter: _TimerRingPainter(
                        progress: progress,
                        trackColor: OrbitTokens.borderHairline,
                        activeColor: OrbitTokens.accentPrimary,
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('FOCUS', style: OrbitTokens.typeMicro),
                        const SizedBox(height: 2),
                        Text(
                          '$mins:$secs',
                          style: OrbitTokens.tabularStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _toggleTimer,
                icon: Icon(_running ? Icons.pause : Icons.play_arrow, size: 15),
                label: Text(_running ? 'Pause' : 'Start'),
              ),
              OutlinedButton(
                onPressed: () {
                  _remainingSeconds.value += 5 * 60;
                },
                child: const Text('+5m'),
              ),
              OutlinedButton(
                onPressed: _resetTimer,
                child: const Text('Reset'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAgenticSummary(List<DetectedIdeStatus>? ides) {
    if (ides == null || ides.isEmpty) {
      return const Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _StatusPill(tone: OrbitStatusTone.unknown, label: 'Antigravity IDE · Unknown'),
          _StatusPill(tone: OrbitStatusTone.unknown, label: 'Claude · Unknown'),
          _StatusPill(tone: OrbitStatusTone.unknown, label: 'ChatGPT · Unknown'),
        ],
      );
    }

    final now = DateTime.now();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final ide in ides)
          () {
            final freshState = DetectedIdeStatus.resolveFreshState(
              ide.state,
              ide.updatedAt,
              now: now,
            );
            return _StatusPill(
              tone: _toneForAgenticState(freshState),
              label: '${switch (ide.source) {
                'antigravity' => 'Antigravity IDE',
                'claude_desktop' => 'Claude',
                'chatgpt_desktop' => 'ChatGPT',
                _ => ide.source,
              }} · ${_labelForAgenticState(freshState)}',
            );
          }(),
      ],
    );
  }
}

class _WorkspaceCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final double height;
  final Widget child;
  final Widget? trailing;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;

  const _WorkspaceCard({
    required this.title,
    required this.icon,
    required this.height,
    required this.child,
    this.trailing,
    required this.onBattery,
    required this.lowBattery,
    required this.highContrast,
  });

  @override
  Widget build(BuildContext context) {
    final sysHighContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final useHighContrast = highContrast || sysHighContrast;
    final radius = BorderRadius.circular(OrbitTokens.radiusMd);

    final Color fillColor = useHighContrast
        ? Colors.black
        : lowBattery
            ? OrbitTokens.bgElevated
            : onBattery
                ? OrbitTokens.bgElevated.withValues(alpha: 0.94)
                : OrbitTokens.bgSurfaceTint;

    final Color borderColor =
        useHighContrast ? Colors.white : OrbitTokens.borderHairline;
    final double borderWidth = useHighContrast ? 2.0 : 1.0;

    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: ClipRRect(
          borderRadius: radius,
          child: Container(
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: borderWidth),
            ),
            child: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(icon, size: 14, color: OrbitTokens.accentPrimary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OrbitTokens.typeMicro,
                            ),
                          ),
                          ?trailing,
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(child: child),
                    ],
                  ),
                ),
                if (!useHighContrast && !lowBattery && !onBattery)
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
            ),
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

class _LiveVoiceDialog extends ConsumerStatefulWidget {
  final BuildContext hostContext;
  final ValueChanged<String> onFeedback;

  const _LiveVoiceDialog({
    required this.hostContext,
    required this.onFeedback,
  });

  @override
  ConsumerState<_LiveVoiceDialog> createState() => _LiveVoiceDialogState();
}

class _LiveVoiceDialogState extends ConsumerState<_LiveVoiceDialog> {
  static const _missingKeyMessage =
      'Add your Gemini API key in Settings to use voice transcription.';

  final AudioCaptureClient _captureClient = const MethodChannelAudioCaptureClient();
  late final VoiceController _controller;

  VoiceControlUiState _overrideState = VoiceControlUiState.idle;
  bool _hasOverrideState = false;
  String? _overrideError;
  int _sheetNonce = 0;

  @override
  void initState() {
    super.initState();
    _controller = VoiceController(
      captureClient: _captureClient,
      audioService: GeminiAudioService(),
    )..addListener(_onControllerChanged);
    _checkAvailability();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      _hasOverrideState = false;
      _overrideError = null;
      _sheetNonce++;
    });
  }

  Future<void> _checkAvailability() async {
    final result = await _captureClient.checkAvailability();
    if (!mounted) return;
    final mapped = switch (result.status) {
      AudioCaptureStatus.ok || AudioCaptureStatus.empty => null,
      AudioCaptureStatus.permissionDenied => VoiceControlUiState.permissionDenied,
      AudioCaptureStatus.micUnavailable => VoiceControlUiState.micUnavailable,
      AudioCaptureStatus.error => VoiceControlUiState.error,
    };
    if (mapped != null) {
      setState(() {
        _hasOverrideState = true;
        _overrideState = mapped;
        _overrideError = result.message;
        _sheetNonce++;
      });
    }
  }

  Future<void> _startListening() async {
    setState(() {
      _hasOverrideState = false;
      _overrideError = null;
    });
    await _controller.startListening();
  }

  Future<void> _stopAndTranscribe() async {
    final apiKey = await ref.read(secureStorageProvider).getGeminiApiKey();
    if (apiKey == null || apiKey.trim().isEmpty) {
      await _controller.cancel();
      if (!mounted) return;
      setState(() {
        _hasOverrideState = true;
        _overrideState = VoiceControlUiState.error;
        _overrideError = _missingKeyMessage;
        _sheetNonce++;
      });
      return;
    }
    await _controller.stopAndTranscribe(apiKey: apiKey.trim());
  }

  Future<void> _handleConfirm(
    String prompt,
    VoiceDestination destination,
  ) async {
    if (destination != VoiceDestination.orbitAction) {
      await Clipboard.setData(ClipboardData(text: prompt));
      if (mounted) Navigator.of(context).pop();
      widget.onFeedback('Prompt copied for ${destination.label}');
      return;
    }

    if (mounted) Navigator.of(context).pop();
    if (!widget.hostContext.mounted) return;

    try {
      final res = await ref.read(geminiServiceProvider).sendPrompt(prompt);
      if (res.proposedAction != null && widget.hostContext.mounted) {
        final approved = await ActionApprovalDialog.requestApproval(
          widget.hostContext,
          res.proposedAction!,
        );
        final executor = DesktopActionExecutor(
          native: ref.read(nativeBridgeProvider),
          api: ref.read(apiClientProvider),
          onCreateTask: (title, priority) async {
            ref.read(tasksProvider.notifier).addTask(title, priority: priority);
          },
          onUpdateTask: (args) async {
            final taskId = args['id'] as String?;
            if (taskId == null || taskId.isEmpty) {
              throw ArgumentError('update_task requires a task id.');
            }
            final tasks = ref.read(tasksProvider);
            final existing = tasks.where((t) => t['id'] == taskId).firstOrNull;
            if (existing == null) {
              throw ArgumentError('Task not found: $taskId');
            }
            ref.read(tasksProvider.notifier).toggleTask(existing);
          },
          onAmbientMixerAction: (args) async {
            final mixer = ref.read(ambientMixerProvider.notifier);
            final action = (args['action'] as String?) ?? 'toggle';
            final preset = args['preset'] as String?;
            if (preset != null && preset.isNotEmpty) {
              mixer.applyPreset(preset);
            } else if (action == 'toggle' ||
                action == 'play' ||
                action == 'pause') {
              mixer.toggleMaster();
            }
          },
        );
        final execResult = await executor.executeApproved(
          res.proposedAction!,
          userApproved: approved,
        );
        widget.onFeedback(execResult.message);
      } else if (res.text.isNotEmpty) {
        widget.onFeedback(res.text);
      }
    } catch (e) {
      widget.onFeedback(redactApiKey(e.toString()));
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_controller.isListening) {
      _controller.cancel();
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveState = _hasOverrideState ? _overrideState : _controller.state;
    final effectiveError = _hasOverrideState ? _overrideError : _controller.errorMessage;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceControlSheet(
          key: ValueKey('fs-voice-sheet-$_sheetNonce-$effectiveState'),
          initialState: effectiveState,
          initialTranscript: _controller.transcript,
          initialDestination: VoiceDestination.orbitAction,
          errorMessage: effectiveError,
          onReRecord: _startListening,
          onDiscard: () {
            if (_controller.isListening) {
              _controller.cancel();
            }
            Navigator.of(context).pop();
          },
          onConfirmSend: _handleConfirm,
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (effectiveState == VoiceControlUiState.listening)
              FilledButton.icon(
                onPressed: _stopAndTranscribe,
                icon: const Icon(Icons.stop_circle_outlined, size: 16),
                label: const Text('Stop & Transcribe'),
              )
            else if (effectiveState == VoiceControlUiState.idle ||
                effectiveState == VoiceControlUiState.error ||
                effectiveState == VoiceControlUiState.review)
              FilledButton.tonalIcon(
                onPressed: _startListening,
                icon: const Icon(Icons.mic_none_outlined, size: 16),
                label: Text(
                  effectiveState == VoiceControlUiState.review
                      ? 'Record Again'
                      : 'Start Listening',
                ),
              ),
          ],
        ),
      ],
    );
  }
}
