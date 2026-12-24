import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/tray_manager.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_backdrop.dart';
import '../../core/theme/orbit_glass.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../dashboard/productivity_widgets.dart';
import '../dashboard/utility_widgets.dart';
import '../dashboard/widget_frame.dart';
import '../fullscreen/fullscreen_workspace.dart';
import '../settings/settings_dialog.dart';

class OrbitShell extends ConsumerStatefulWidget {
  final bool enableNativePolling;

  const OrbitShell({super.key, this.enableNativePolling = true});

  @override
  ConsumerState<OrbitShell> createState() => _OrbitShellState();
}

class _OrbitShellState extends ConsumerState<OrbitShell> {
  Timer? _pollTimer;
  Timer? _clipboardTimer;
  TrayIcon? _trayIcon;
  Menu? _trayMenu;
  ListenerId? _trayListenerId;
  ListenerId? _menuListenerId;
  bool _wasFullscreen = false;
  int _outsideTicks = 0;

  @override
  void initState() {
    super.initState();
    if (widget.enableNativePolling) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(nativeBridgeProvider).setOverlayMode(OverlayMode.indicator);
        }
      });
      if (TrayManager.instance.isSupported()) {
        final icons = TrayManager.instance.getAll();
        if (icons.isNotEmpty) {
          _trayIcon = icons.first;
          _trayListenerId = _trayIcon!.addListener(_onTrayIconEvent);
          _trayMenu = _trayIcon!.getContextMenu();
          if (_trayMenu != null) {
            _menuListenerId = _trayMenu!.addListener(_onTrayMenuEvent);
          }
        }
      }
      _startPolling();
    }
  }

  void _startPolling() {
    _pollTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      final bridge = ref.read(nativeBridgeProvider);
      final shellMode = ref.read(orbitShellModeProvider);

      // Orbit's user-launched Full-Screen Mode never self-hides on 3rd-party checks.
      if (shellMode != OrbitShellMode.fullScreenWorkspace) {
        final fsCheck = await bridge.checkThirdPartyFullscreen(selfPid: pid);
        if (fsCheck.isThirdPartyFullscreen && !fsCheck.isSelfWindow) {
          if (shellMode != OrbitShellMode.hiddenThirdPartyFullscreen) {
            _wasFullscreen = true;
            _outsideTicks = 0;
            await ref
                .read(orbitShellModeProvider.notifier)
                .setMode(OrbitShellMode.hiddenThirdPartyFullscreen);
          }
          return;
        }
        if (!fsCheck.isThirdPartyFullscreen &&
            _wasFullscreen &&
            shellMode == OrbitShellMode.hiddenThirdPartyFullscreen) {
          _wasFullscreen = false;
          await ref
              .read(orbitShellModeProvider.notifier)
              .setMode(OrbitShellMode.collapsedPill);
          return;
        }
      } else {
        return;
      }

      final cursor = await bridge.getCursorPosition();
      if (cursor == null) return;

      final mode = ref.read(overlayModeProvider);
      if (mode == OverlayMode.indicator) {
        final monitor = await bridge.getPrimaryMonitorBounds();
        final bounds = await bridge.getWindowBounds();
        final centerX = monitor.left + monitor.width / 2;
        final inTopHotZone = cursor.dx >= centerX - 220 &&
            cursor.dx <= centerX + 220 &&
            cursor.dy >= monitor.top &&
            cursor.dy <= monitor.top + 16;
        final inPillBounds = bounds != null && bounds.inflate(8).contains(cursor);
        if ((inTopHotZone || inPillBounds) &&
            shellMode == OrbitShellMode.collapsedPill) {
          _outsideTicks = 0;
          await ref
              .read(orbitShellModeProvider.notifier)
              .setMode(OrbitShellMode.expandedStrip);
        }
      } else if (mode == OverlayMode.strip || mode == OverlayMode.dashboard) {
        final isTopRoute = mounted && (ModalRoute.of(context)?.isCurrent ?? true);
        if (!isTopRoute) {
          _outsideTicks = 0;
          return;
        }
        final bounds = await bridge.getWindowBounds();
        if (bounds == null) return;
        final expanded = bounds.inflate(16);
        if (expanded.contains(cursor)) {
          _outsideTicks = 0;
        } else {
          _outsideTicks++;
          if (_outsideTicks >= 3) {
            _outsideTicks = 0;
            await ref
                .read(orbitShellModeProvider.notifier)
                .setMode(OrbitShellMode.collapsedPill);
          }
        }
      }
    });

    _clipboardTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final text = await ref.read(nativeBridgeProvider).getClipboardText();
      if (text != null) {
        ref.read(clipboardHistoryProvider.notifier).captureIfNew(text);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _clipboardTimer?.cancel();
    if (_trayIcon != null && _trayListenerId != null) {
      _trayIcon!.removeListener(_trayListenerId!);
    }
    if (_trayMenu != null && _menuListenerId != null) {
      _trayMenu!.removeListener(_menuListenerId!);
    }
    super.dispose();
  }

  void _onTrayIconEvent(TrayIconEvent event) {
    if (event is TrayIconClickedEvent) {
      ref
          .read(orbitShellModeProvider.notifier)
          .setMode(OrbitShellMode.dashboardOverlay);
    }
  }

  void _onTrayMenuEvent(MenuEvent event) {
    if (event is! MenuItemClickedEvent) return;
    final item = _trayMenu?.getItemById(event.itemId);
    switch (item?.label) {
      case 'Open Dashboard':
        ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay);
        break;
      case 'Sync Now':
        ref.read(syncProvider.notifier).syncNow();
        break;
      case 'Exit Orbit':
        SystemNavigator.pop();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final shellMode = ref.watch(orbitShellModeProvider);
    final overlayMode = ref.watch(overlayModeProvider);
    final a11y = ref.watch(accessibilityOverridesProvider);
    final effectiveHighContrast =
        a11y.highContrast || (MediaQuery.maybeHighContrastOf(context) ?? false);

    final Widget content;
    if (shellMode == OrbitShellMode.fullScreenWorkspace ||
        overlayMode == OverlayMode.fullscreen) {
      content = FullscreenWorkspace(
        animateBackdrop: widget.enableNativePolling,
        onExit: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay),
      );
    } else if (overlayMode == OverlayMode.hidden ||
        shellMode == OrbitShellMode.hiddenThirdPartyFullscreen) {
      content = const SizedBox.shrink();
    } else if (overlayMode == OverlayMode.dashboard) {
      content = _DashboardWorkspace(animateBackdrop: widget.enableNativePolling);
    } else if (shellMode == OrbitShellMode.expandedStrip ||
        overlayMode == OverlayMode.strip) {
      content = _ExpandedPillStrip(
        onCollapse: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.collapsedPill),
        onExpandDashboard: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay),
      );
    } else {
      content = _CollapsedPillIsland(
        onExpandStrip: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.expandedStrip),
        onOpenDashboard: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay),
      );
    }

    if (effectiveHighContrast) {
      return Theme(data: OrbitTokens.highContrastTheme(), child: content);
    }
    return content;
  }
}

class _CollapsedPillIsland extends ConsumerWidget {
  final VoidCallback onExpandStrip;
  final VoidCallback onOpenDashboard;

  const _CollapsedPillIsland({
    required this.onExpandStrip,
    required this.onOpenDashboard,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(systemMetricsProvider).value;
    final ides = ref.watch(detectedIdesProvider).value;
    final power = ref.watch(powerStatusProvider).value;
    final a11y = ref.watch(accessibilityOverridesProvider);
    final onBattery = power != null && power.isAvailable && !power.isOnAc;

    final cpuLabel = metrics?.cpuPercent != null
        ? 'CPU ${metrics!.cpuPercent!.round()}%'
        : 'CPU --';
    final ramLabel = metrics?.ramPercent != null
        ? 'RAM ${metrics!.ramPercent!.round()}%'
        : 'RAM --';

    final antigravityTone = _ideTone(ides, 'antigravity');
    final swarmTone = _swarmTone(ides);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
          child: MouseRegion(
            onEnter: (_) => onExpandStrip(),
            child: GestureDetector(
              onTap: onExpandStrip,
              onDoubleTap: onOpenDashboard,
              child: OrbitGlassSurface(
                borderRadius: OrbitTokens.radiusPill,
                onBattery: onBattery,
                highContrast: a11y.highContrast,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                  height: 36,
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
                      Text(
                        cpuLabel,
                        style: OrbitTokens.tabularStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        ramLabel,
                        style: OrbitTokens.tabularStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _TinyStatusDot(tone: antigravityTone, tooltip: 'Antigravity: ${antigravityTone.label}'),
                      const SizedBox(width: 5),
                      _TinyStatusDot(tone: swarmTone, tooltip: '/swarm: ${swarmTone.label}'),
                      const SizedBox(width: 10),
                      const Text(
                        'Ctrl+Space',
                        style: OrbitTokens.typeMicro,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandedPillStrip extends ConsumerWidget {
  final VoidCallback onCollapse;
  final VoidCallback onExpandDashboard;

  const _ExpandedPillStrip({
    required this.onCollapse,
    required this.onExpandDashboard,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(systemMetricsProvider).value;
    final ides = ref.watch(detectedIdesProvider).value;
    final power = ref.watch(powerStatusProvider).value;
    final a11y = ref.watch(accessibilityOverridesProvider);
    final onBattery = power != null && power.isAvailable && !power.isOnAc;

    final cpu = metrics?.cpuPercent != null ? '${metrics!.cpuPercent!.round()}%' : '--';
    final ram = metrics?.ramPercent != null ? '${metrics!.ramPercent!.round()}%' : '--';
    final gpu = (metrics?.gpuAvailable == true && metrics?.gpuPercent != null)
        ? '${metrics!.gpuPercent!.round()}%'
        : 'N/A';

    final antigravityTone = _ideTone(ides, 'antigravity');
    final claudeTone = _ideTone(ides, 'claude_code');
    final swarmTone = _swarmTone(ides);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: OrbitGlassSurface(
            borderRadius: OrbitTokens.radiusPill,
            onBattery: onBattery,
            highContrast: a11y.highContrast,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: SizedBox(
              height: 64,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MetricChip(label: 'CPU', value: cpu),
                    const SizedBox(width: 8),
                    _MetricChip(label: 'RAM', value: ram),
                    const SizedBox(width: 8),
                    _MetricChip(label: 'GPU', value: gpu),
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: 'Play / Pause media',
                      icon: const Icon(Icons.play_arrow, size: 18),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      onPressed: () => ref
                          .read(nativeBridgeProvider)
                          .sendMediaAction(MediaControlAction.playPause),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '25:00',
                      style: OrbitTokens.tabularStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 10),
                    IconButton(
                      tooltip: 'Voice control',
                      icon: const Icon(Icons.mic_none, size: 18),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      onPressed: onExpandDashboard,
                    ),
                    const SizedBox(width: 8),
                    _StripStatusPill(label: 'Antigravity', tone: antigravityTone),
                    const SizedBox(width: 6),
                    _StripStatusPill(label: 'Claude', tone: claudeTone),
                    const SizedBox(width: 6),
                    _StripStatusPill(label: '/swarm', tone: swarmTone),
                    const SizedBox(width: 12),
                    FilledButton.tonal(
                      onPressed: onExpandDashboard,
                      child: const Text('Dashboard', style: TextStyle(fontSize: 11)),
                    ),
                    IconButton(
                      tooltip: 'Collapse pill',
                      icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      padding: EdgeInsets.zero,
                      onPressed: onCollapse,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  final String label;
  final String value;

  const _MetricChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: OrbitTokens.bgElevated.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: OrbitTokens.typeMicro),
          const SizedBox(width: 4),
          Text(
            value,
            style: OrbitTokens.tabularStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _TinyStatusDot extends StatelessWidget {
  final OrbitStatusTone tone;
  final String tooltip;

  const _TinyStatusDot({required this.tone, required this.tooltip});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: tone.color, shape: BoxShape.circle),
      ),
    );
  }
}

class _StripStatusPill extends StatelessWidget {
  final String label;
  final OrbitStatusTone tone;

  const _StripStatusPill({required this.label, required this.tone});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tone.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(color: tone.color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(tone.icon, size: 11, color: tone.color),
          const SizedBox(width: 4),
          Text(
            '$label · ${tone.label}',
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _DashboardWorkspace extends ConsumerWidget {
  final bool animateBackdrop;

  const _DashboardWorkspace({required this.animateBackdrop});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layouts = ref.watch(layoutsProvider);
    final activeId = ref.watch(activeLayoutIdProvider);
    final layoutMode = ref.watch(layoutModeProvider);
    final sync = ref.watch(syncProvider);
    final editGrid = ref.watch(editGridProvider);
    final power = ref.watch(powerStatusProvider).value;
    final a11y = ref.watch(accessibilityOverridesProvider);

    final onBattery = power != null && power.isAvailable && !power.isOnAc;
    final lowBattery = onBattery && (power.batteryPercent ?? 100) <= 20;
    final highContrast =
        a11y.highContrast || (MediaQuery.maybeHighContrastOf(context) ?? false);
    final reducedMotion =
        a11y.reducedMotion || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

    final activeLayout = layouts.firstWhere(
      (l) => l['id'] == activeId,
      orElse: () => layouts.first,
    );

    final placements = LayoutsNotifier.safeParseWidgets(activeLayout['layout']);

    final powerBadgeLabel = switch (power) {
      null => 'Power ?',
      PowerStatus(isAvailable: false) => 'Power ?',
      PowerStatus(isOnAc: true) => 'AC · Live',
      _ when lowBattery => 'Low Battery',
      _ => 'Battery · Paused',
    };

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: OrbitBackdrop(
              animate: animateBackdrop,
              onBattery: onBattery,
              reducedMotion: reducedMotion,
              intensity: highContrast ? 0.0 : 0.55,
            ),
          ),
          Column(
            children: [
              // Top workspace command bar with frosted blur
              ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: highContrast ? 0 : (onBattery ? 6 : 16),
                    sigmaY: highContrast ? 0 : (onBattery ? 6 : 16),
                  ),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: highContrast
                          ? Colors.black
                          : OrbitTokens.bgSurface.withValues(alpha: onBattery ? 0.94 : 0.72),
                      border: Border(
                        bottom: BorderSide(
                          color: highContrast
                              ? Colors.white
                              : OrbitTokens.borderHairline,
                        ),
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: OrbitTokens.accentSubtle,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: OrbitTokens.accentPrimary.withValues(alpha: 0.5),
                              ),
                            ),
                            child: const Icon(
                              Icons.blur_circular,
                              color: OrbitTokens.accentPrimary,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Orbit',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(width: 12),
                          DropdownButton<String>(
                            value: activeLayout['id'] as String,
                            underline: const SizedBox.shrink(),
                            items: layouts
                                .map((l) => DropdownMenuItem<String>(
                                      value: l['id'] as String,
                                      child: Text(
                                        (l['name'] as String?) ?? 'Layout',
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (id) {
                              if (id != null) {
                                ref.read(activeLayoutIdProvider.notifier).select(id);
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'New Layout',
                            icon: const Icon(Icons.add_box_outlined, size: 18),
                            onPressed: () => ref
                                .read(layoutsProvider.notifier)
                                .createLayout(
                                  'Layout ${layouts.length + 1}',
                                  mode: layoutMode.name,
                                ),
                          ),
                          if (layouts.length > 1)
                            IconButton(
                              tooltip: 'Delete Current Layout',
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () => ref
                                  .read(layoutsProvider.notifier)
                                  .deleteLayout(activeLayout['id'] as String),
                            ),
                          const SizedBox(width: 8),
                          // Layout mode switcher (overlay vs fullscreen)
                          SegmentedButton<LayoutMode>(
                            segments: const [
                              ButtonSegment(
                                value: LayoutMode.overlay,
                                label: Text('Overlay', style: TextStyle(fontSize: 11)),
                              ),
                              ButtonSegment(
                                value: LayoutMode.fullscreen,
                                label: Text('Full-Screen', style: TextStyle(fontSize: 11)),
                              ),
                            ],
                            selected: {layoutMode},
                            showSelectedIcon: false,
                            style: ButtonStyle(
                              visualDensity: VisualDensity.compact,
                              padding: WidgetStateProperty.all(
                                const EdgeInsets.symmetric(horizontal: 8),
                              ),
                            ),
                            onSelectionChanged: (next) {
                              final target = next.first;
                              ref.read(layoutModeProvider.notifier).setMode(target);
                              if (target == LayoutMode.fullscreen) {
                                ref
                                    .read(orbitShellModeProvider.notifier)
                                    .setMode(OrbitShellMode.fullScreenWorkspace);
                              }
                            },
                          ),
                          const SizedBox(width: 10),
                          _StripStatusPill(
                            label: powerBadgeLabel,
                            tone: onBattery
                                ? OrbitStatusTone.paused
                                : (power?.isAvailable == true
                                    ? OrbitStatusTone.done
                                    : OrbitStatusTone.unknown),
                          ),
                          const SizedBox(width: 8),
                          TextButton.icon(
                            onPressed: () => ref.read(editGridProvider.notifier).toggle(),
                            icon: Icon(
                              editGrid ? Icons.grid_on : Icons.grid_off_outlined,
                              size: 16,
                            ),
                            label: Text(
                              editGrid ? 'Grid On' : 'Edit Grid',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          if (sync.conflicts.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Chip(
                                label: Text(
                                  '${sync.conflicts.length} conflict(s)',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                backgroundColor:
                                    OrbitTokens.accentWarning.withValues(alpha: 0.2),
                              ),
                            ),
                          TextButton.icon(
                            onPressed: sync.syncing
                                ? null
                                : () => ref.read(syncProvider.notifier).syncNow(),
                            icon: sync.syncing
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.sync, size: 16),
                            label: Text(
                              sync.pendingCount > 0
                                  ? 'Sync (${sync.pendingCount})'
                                  : 'Synced',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Restore hidden widgets',
                            icon: const Icon(Icons.widgets_outlined, size: 18),
                            onSelected: (instanceId) {
                              final updated = placements
                                  .map((p) => p.instanceId == instanceId
                                      ? p.copyWith(visible: true)
                                      : p)
                                  .toList();
                              ref
                                  .read(layoutsProvider.notifier)
                                  .updateLayoutWidgets(
                                      activeLayout['id'] as String, updated);
                            },
                            itemBuilder: (_) {
                              final hidden = placements.where((p) => !p.visible).toList();
                              if (hidden.isEmpty) {
                                return const [
                                  PopupMenuItem<String>(
                                    enabled: false,
                                    child: Text('All widgets visible'),
                                  ),
                                ];
                              }
                              return hidden
                                  .map((p) => PopupMenuItem(
                                      value: p.instanceId,
                                      child: Text('Show ${p.widgetType}')))
                                  .toList();
                            },
                          ),
                          IconButton(
                            tooltip: 'Enter Full-Screen Mode',
                            icon: const Icon(Icons.fullscreen, size: 18),
                            onPressed: () {
                              ref
                                  .read(layoutModeProvider.notifier)
                                  .setMode(LayoutMode.fullscreen);
                              ref
                                  .read(orbitShellModeProvider.notifier)
                                  .setMode(OrbitShellMode.fullScreenWorkspace);
                            },
                          ),
                          IconButton(
                            tooltip: 'Settings & Account',
                            icon: const Icon(Icons.settings_outlined, size: 18),
                            onPressed: () => showDialog(
                              context: context,
                              builder: (_) => const SettingsDialog(),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Collapse to Top Pill',
                            icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                            onPressed: () => ref
                                .read(orbitShellModeProvider.notifier)
                                .setMode(OrbitShellMode.collapsedPill),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Bounded draggable & resizable widget canvas (scrollable both axes)
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final canvasW = constraints.maxWidth.clamp(1040.0, 2400.0);
                    final canvasH = constraints.maxHeight.clamp(640.0, 1200.0);
                    return SingleChildScrollView(
                      scrollDirection: Axis.vertical,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: canvasW,
                          height: canvasH,
                          child: Stack(
                            children: [
                              for (final placement
                                  in placements.where((p) => p.visible))
                                DraggableResizableWidgetFrame(
                                  placement: placement,
                                  title: _titleFor(placement.widgetType),
                                  icon: _iconFor(placement.widgetType),
                                  onBattery: onBattery,
                                  lowBattery: lowBattery,
                                  highContrast: highContrast,
                                  reducedMotion: reducedMotion,
                                  onMove: (delta) {
                                    final nextX = (placement.x + delta.dx).clamp(
                                      0.0,
                                      (constraints.maxWidth - placement.width)
                                          .clamp(0.0, 2000.0),
                                    );
                                    final nextY =
                                        (placement.y + delta.dy).clamp(0.0, 900.0);
                                    final updated = placements
                                        .map((p) => p.instanceId ==
                                                placement.instanceId
                                            ? p.copyWith(x: nextX, y: nextY)
                                            : p)
                                        .toList();
                                    ref
                                        .read(layoutsProvider.notifier)
                                        .updateLayoutWidgets(
                                          activeLayout['id'] as String,
                                          updated,
                                        );
                                  },
                                  onResize: (size) {
                                    final updated = placements
                                        .map((p) => p.instanceId ==
                                                placement.instanceId
                                            ? p.copyWith(
                                                width: size.width,
                                                height: size.height,
                                              )
                                            : p)
                                        .toList();
                                    ref
                                        .read(layoutsProvider.notifier)
                                        .updateLayoutWidgets(
                                          activeLayout['id'] as String,
                                          updated,
                                        );
                                  },
                                  onHide: () {
                                    final updated = placements
                                        .map((p) => p.instanceId ==
                                                placement.instanceId
                                            ? p.copyWith(visible: false)
                                            : p)
                                        .toList();
                                    ref
                                        .read(layoutsProvider.notifier)
                                        .updateLayoutWidgets(
                                          activeLayout['id'] as String,
                                          updated,
                                        );
                                  },
                                  child: _buildWidgetBody(placement.widgetType),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _titleFor(String type) {
    switch (type) {
      case 'tasks':
        return 'Tasks';
      case 'focus':
        return 'Focus Timer';
      case 'notes':
        return 'Notes';
      case 'ai':
        return 'Orbit AI';
      case 'system':
        return 'System & Media';
      case 'launcher':
        return 'Launcher & Clipboard';
      default:
        return type;
    }
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'tasks':
        return Icons.check_circle_outline;
      case 'focus':
        return Icons.timer_outlined;
      case 'notes':
        return Icons.note_alt_outlined;
      case 'ai':
        return Icons.auto_awesome;
      case 'system':
        return Icons.monitor_heart_outlined;
      case 'launcher':
        return Icons.rocket_launch_outlined;
      default:
        return Icons.widgets_outlined;
    }
  }

  Widget _buildWidgetBody(String type) {
    switch (type) {
      case 'tasks':
        return const TasksWidget();
      case 'focus':
        return const FocusWidget();
      case 'notes':
        return const NotesWidget();
      case 'ai':
        return const AiCompanionWidget();
      case 'system':
        return const SystemMediaWidget();
      case 'launcher':
        return const LauncherClipboardWidget();
      default:
        return Center(child: Text('Unknown widget: $type'));
    }
  }
}

OrbitStatusTone _ideTone(List<DetectedIdeStatus>? ides, String source) {
  if (ides == null || ides.isEmpty) return OrbitStatusTone.unknown;
  for (final ide in ides) {
    if (ide.source.toLowerCase() == source) {
      return switch (ide.state) {
        AgenticTaskState.working => OrbitStatusTone.working,
        AgenticTaskState.done => OrbitStatusTone.done,
        AgenticTaskState.idle => OrbitStatusTone.idle,
        AgenticTaskState.error => OrbitStatusTone.error,
        AgenticTaskState.unknown => OrbitStatusTone.unknown,
      };
    }
  }
  return OrbitStatusTone.unknown;
}

OrbitStatusTone _swarmTone(List<DetectedIdeStatus>? ides) {
  if (ides == null || ides.isEmpty) return OrbitStatusTone.unknown;
  for (final ide in ides) {
    if (ide.swarmState != null) {
      return switch (ide.swarmState!) {
        AgenticTaskState.working => OrbitStatusTone.working,
        AgenticTaskState.done => OrbitStatusTone.done,
        AgenticTaskState.idle => OrbitStatusTone.idle,
        AgenticTaskState.error => OrbitStatusTone.error,
        AgenticTaskState.unknown => OrbitStatusTone.unknown,
      };
    }
  }
  return OrbitStatusTone.unknown;
}
