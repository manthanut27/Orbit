import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/legacy.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../dashboard/productivity_widgets.dart';
import '../dashboard/utility_widgets.dart';
import '../dashboard/widget_frame.dart';
import '../settings/settings_dialog.dart';

class OrbitShell extends ConsumerStatefulWidget {
  final bool enableNativePolling;

  const OrbitShell({super.key, this.enableNativePolling = true});

  @override
  ConsumerState<OrbitShell> createState() => _OrbitShellState();
}

class _OrbitShellState extends ConsumerState<OrbitShell> with TrayListener {
  Timer? _pollTimer;
  Timer? _clipboardTimer;
  bool _wasFullscreen = false;

  @override
  void initState() {
    super.initState();
    if (widget.enableNativePolling) {
      trayManager.addListener(this);
      _startPolling();
    }
  }

  void _startPolling() {
    _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final bridge = ref.read(nativeBridgeProvider);
      final isFs = await bridge.isFullscreenForegroundAppActive();
      final mode = ref.read(overlayModeProvider);

      if (isFs && mode != OverlayMode.hidden) {
        _wasFullscreen = true;
        await ref.read(overlayModeProvider.notifier).setMode(OverlayMode.hidden);
        return;
      }
      if (!isFs && _wasFullscreen && mode == OverlayMode.hidden) {
        _wasFullscreen = false;
        await ref.read(overlayModeProvider.notifier).setMode(OverlayMode.indicator);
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
    if (widget.enableNativePolling) {
      trayManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  void onTrayIconMouseDown() {
    ref.read(overlayModeProvider.notifier).setMode(OverlayMode.dashboard);
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        ref.read(overlayModeProvider.notifier).setMode(OverlayMode.dashboard);
        break;
      case 'sync':
        ref.read(syncProvider.notifier).syncNow();
        break;
      case 'exit':
        SystemNavigator.pop();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(overlayModeProvider);
    if (mode == OverlayMode.indicator) {
      return _TopEdgeIndicator(
        onHoverOpen: () => ref.read(overlayModeProvider.notifier).setMode(OverlayMode.dashboard),
      );
    }

    if (mode == OverlayMode.hidden) {
      return const SizedBox.shrink();
    }

    return const _DashboardWorkspace();
  }
}

class _TopEdgeIndicator extends StatelessWidget {
  final VoidCallback onHoverOpen;

  const _TopEdgeIndicator({required this.onHoverOpen});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MouseRegion(
        onEnter: (_) => onHoverOpen(),
        child: GestureDetector(
          onTap: onHoverOpen,
          child: Center(
            child: Container(
              width: 140,
              height: 12,
              decoration: BoxDecoration(
                color: OrbitTokens.accentPrimary.withValues(alpha: 0.9),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                boxShadow: [
                  BoxShadow(
                    color: OrbitTokens.accentPrimary.withValues(alpha: 0.35),
                    blurRadius: 8,
                  ),
                ],
              ),
              child: const Center(
                child: SizedBox(
                  width: 36,
                  height: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white70,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                    ),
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

class _DashboardWorkspace extends ConsumerWidget {
  const _DashboardWorkspace();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layouts = ref.watch(layoutsProvider);
    final activeId = ref.watch(activeLayoutIdProvider);
    final sync = ref.watch(syncProvider);

    final activeLayout = layouts.firstWhere(
      (l) => l['id'] == activeId,
      orElse: () => layouts.first,
    );

    final rawWidgets = ((activeLayout['layout'] as Map<String, dynamic>?)?['widgets'] as List<dynamic>?) ?? [];
    final placements = rawWidgets
        .map((w) => WidgetPlacement.fromJson(w as Map<String, dynamic>))
        .toList();

    return Scaffold(
      body: Column(
        children: [
          // Top workspace bar
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              color: OrbitTokens.bgCard,
              border: Border(bottom: BorderSide(color: OrbitTokens.borderSubtle)),
            ),
            child: Row(
              children: [
                const Icon(Icons.blur_circular, color: OrbitTokens.accentPrimary, size: 20),
                const SizedBox(width: 8),
                const Text('Orbit', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(width: 16),
                DropdownButton<String>(
                  value: activeLayout['id'] as String,
                  underline: const SizedBox.shrink(),
                  items: layouts
                      .map((l) => DropdownMenuItem<String>(
                            value: l['id'] as String,
                            child: Text((l['name'] as String?) ?? 'Layout', style: const TextStyle(fontSize: 13)),
                          ))
                      .toList(),
                  onChanged: (id) {
                    if (id != null) ref.read(activeLayoutIdProvider.notifier).select(id);
                  },
                ),
                IconButton(
                  tooltip: 'New Layout',
                  icon: const Icon(Icons.add_box_outlined, size: 18),
                  onPressed: () => ref.read(layoutsProvider.notifier).createLayout('Layout ${layouts.length + 1}'),
                ),
                const Spacer(),
                if (sync.conflicts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Chip(
                      label: Text('${sync.conflicts.length} conflict(s)', style: const TextStyle(fontSize: 11)),
                      backgroundColor: OrbitTokens.accentWarning.withValues(alpha: 0.2),
                    ),
                  ),
                TextButton.icon(
                  onPressed: sync.syncing ? null : () => ref.read(syncProvider.notifier).syncNow(),
                  icon: sync.syncing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync, size: 16),
                  label: Text(
                    sync.pendingCount > 0 ? 'Sync (${sync.pendingCount})' : 'Synced',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Restore hidden widgets',
                  icon: const Icon(Icons.widgets_outlined, size: 18),
                  onSelected: (instanceId) {
                    final updated = placements
                        .map((p) => p.instanceId == instanceId ? p.copyWith(visible: true) : p)
                        .toList();
                    ref.read(layoutsProvider.notifier).updateLayoutWidgets(activeLayout['id'] as String, updated);
                  },
                  itemBuilder: (_) => placements
                      .where((p) => !p.visible)
                      .map((p) => PopupMenuItem(value: p.instanceId, child: Text('Show ${p.widgetType}')))
                      .toList(),
                ),
                IconButton(
                  tooltip: 'Settings & Account',
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  onPressed: () => showDialog(context: context, builder: (_) => const SettingsDialog()),
                ),
                IconButton(
                  tooltip: 'Minimize to Top Indicator',
                  icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                  onPressed: () => ref.read(overlayModeProvider.notifier).setMode(OverlayMode.indicator),
                ),
              ],
            ),
          ),
          // Bounded draggable & resizable widget canvas
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight.clamp(640.0, 1200.0),
                    child: Stack(
                      children: [
                        for (final placement in placements.where((p) => p.visible))
                          DraggableResizableWidgetFrame(
                            placement: placement,
                            title: _titleFor(placement.widgetType),
                            icon: _iconFor(placement.widgetType),
                            onMove: (delta) {
                              final nextX = (placement.x + delta.dx).clamp(0.0, (constraints.maxWidth - placement.width).clamp(0.0, 2000.0));
                              final nextY = (placement.y + delta.dy).clamp(0.0, 900.0);
                              final updated = placements
                                  .map((p) => p.instanceId == placement.instanceId ? p.copyWith(x: nextX, y: nextY) : p)
                                  .toList();
                              ref.read(layoutsProvider.notifier).updateLayoutWidgets(activeLayout['id'] as String, updated);
                            },
                            onResize: (size) {
                              final updated = placements
                                  .map((p) => p.instanceId == placement.instanceId
                                      ? p.copyWith(width: size.width, height: size.height)
                                      : p)
                                  .toList();
                              ref.read(layoutsProvider.notifier).updateLayoutWidgets(activeLayout['id'] as String, updated);
                            },
                            onHide: () {
                              final updated = placements
                                  .map((p) => p.instanceId == placement.instanceId ? p.copyWith(visible: false) : p)
                                  .toList();
                              ref.read(layoutsProvider.notifier).updateLayoutWidgets(activeLayout['id'] as String, updated);
                            },
                            child: _buildWidgetBody(placement.widgetType),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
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
