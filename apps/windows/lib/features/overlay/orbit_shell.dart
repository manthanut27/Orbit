import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/tray_manager.dart' hide Image;
import 'package:win32/win32.dart' show HWND;
import 'package:window_manager/window_manager.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_backdrop.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/hotkey_service.dart';
import '../../platform/windows/local_dev_probe.dart';
import '../../platform/windows/smtc_service.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../ai/action_approval_dialog.dart';
import '../ai/desktop_tools.dart';
import '../ai/gemini_service.dart';
import '../ambient_audio/ambient_mixer_widget.dart';
import '../dashboard/productivity_widgets.dart';
import '../dashboard/utility_widgets.dart';
import '../dev_utilities/dev_utilities_widgets.dart';
import '../fullscreen/fullscreen_workspace.dart';
import '../ledge/ledge_clipboard_store.dart';
import '../ledge/ledge_launcher_grid.dart';
import '../ledge/ledge_music_bars.dart';
import '../ledge/ledge_nook_views.dart';
import '../ledge/ledge_tray_store.dart';
import '../settings/settings_dialog.dart';
import '../spotify/spotify_widget.dart';
import '../voice/gemini_audio_service.dart';
import '../voice/voice_control_sheet.dart';
import '../voice/voice_controller.dart';
import '../wallpaper/wallpaper_controller.dart';

// Orbit Island pitch-black palette (mirrors docs/DESIGN.md).
const Color _kLedgeBlack = Color(0xFF000000);
const Color _kLedgeBlue = Color(0xFF0A84FF);
const Color _kLedgeOrange = Color(0xFFFF9F0A);
const Color _kLedgeGreen = Color(0xFF30D158);
const Color _kLedgeYellow = Color(0xFFFFD60A);
const Color _kLedgeRed = Color(0xFFFF453A);
const Color _kLedgeWhite55 = Color(0x8CFFFFFF);
const Color _kLedgeWhite18 = Color(0x2EFFFFFF);
const Color _kLedgeWhite10 = Color(0x1AFFFFFF);
const Color _kLedgeWhite08 = Color(0x14FFFFFF);

enum _LedgeTab { home, tray, clipboard, ai, notes, stats, grid }

class RequestedLedgeTabNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void request(String tab) => state = tab;

  void clear() => state = null;
}

final requestedLedgeTabProvider =
    NotifierProvider<RequestedLedgeTabNotifier, String?>(
  RequestedLedgeTabNotifier.new,
);

class OrbitShell extends ConsumerStatefulWidget {
  final bool enableNativePolling;

  const OrbitShell({super.key, this.enableNativePolling = true});

  @override
  ConsumerState<OrbitShell> createState() => _OrbitShellState();
}

class _OrbitShellState extends ConsumerState<OrbitShell> {
  Timer? _pollTimer;
  Timer? _metricsTimer;
  Timer? _ideDetectTimer;
  Timer? _clipboardTimer;
  Rect? _cachedMonitor;
  DateTime _monitorCachedAt = DateTime.fromMillisecondsSinceEpoch(0);
  TrayIcon? _trayIcon;
  Menu? _trayMenu;
  ListenerId? _trayListenerId;
  ListenerId? _menuListenerId;
  HotkeyService? _hotkeyService;
  StreamSubscription<int>? _hotkeySub;
  bool _voiceDialogOpen = false;
  bool _wasFullscreen = false;
  bool _pollInFlight = false;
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
      if (Platform.isWindows) {
        _initVoiceHotkeys();
      }
      _startPolling();
    }
  }

  Future<void> _initVoiceHotkeys() async {
    final service = ref.read(hotkeyServiceProvider);
    _hotkeyService = service;
    _hotkeySub = service.onHotkeyPressed.listen(_onVoiceHotkeyPressed);

    final copilot = await service.registerHotkey(
      id: HotkeyService.copilotHotkeyId,
      modifiers: HotkeyService.copilotModifiers,
      vkCode: HotkeyService.copilotVkCode,
    );
    final fallback = await service.registerHotkey(
      id: HotkeyService.fallbackHotkeyId,
      modifiers: HotkeyService.fallbackModifiers,
      vkCode: HotkeyService.fallbackVkCode,
    );
    if (!mounted) return;
    ref.read(voiceHotkeyStatusProvider.notifier).update(
          copilot: copilot,
          fallback: fallback,
        );
  }

  Future<void> _onVoiceHotkeyPressed(int id) async {
    if (!mounted) return;
    if (id != HotkeyService.copilotHotkeyId &&
        id != HotkeyService.fallbackHotkeyId) {
      return;
    }

    // Wake Orbit if it is currently hidden in the tray or collapsed.
    final overlayMode = ref.read(overlayModeProvider);
    if (overlayMode == OverlayMode.hidden ||
        overlayMode == OverlayMode.indicator ||
        overlayMode == OverlayMode.strip) {
      await ref
          .read(orbitShellModeProvider.notifier)
          .setMode(OrbitShellMode.dashboardOverlay);
    }

    if (Platform.isWindows) {
      try {
        final window = WindowManager.instance.getCurrent();
        window?.show();
        window?.focus();
      } catch (_) {
        // Non-fatal if window manager handle isn't ready.
      }
    }

    if (!mounted || _voiceDialogOpen) return;
    _voiceDialogOpen = true;
    try {
      await _openVoiceDialog(
        context,
        ref,
        initialDestination: VoiceDestination.orbitAction,
      );
    } finally {
      _voiceDialogOpen = false;
    }
  }

  void _startPolling() {
    _pollTimer = Timer.periodic(const Duration(milliseconds: 200), (_) async {
      if (!mounted || _pollInFlight) return;
      _pollInFlight = true;
      try {
        final bridge = ref.read(nativeBridgeProvider);
        final shellMode = ref.read(orbitShellModeProvider);

        // Orbit's user-launched Full-Screen Mode never self-hides on 3rd-party checks.
        if (shellMode != OrbitShellMode.fullScreenWorkspace) {
          final fsCheck = await bridge.checkThirdPartyFullscreen(selfPid: pid);
          if (!mounted) return;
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
        if (!mounted || cursor == null) return;

        final mode = ref.read(overlayModeProvider);
        if (mode == OverlayMode.hidden || mode == OverlayMode.indicator) {
          final now = DateTime.now();
          if (_cachedMonitor == null ||
              now.difference(_monitorCachedAt) > const Duration(seconds: 5)) {
            _cachedMonitor = await bridge.getPrimaryMonitorBounds();
            if (!mounted) return;
            _monitorCachedAt = now;
          }
          final monitor = _cachedMonitor!;
          final centerX = monitor.left + monitor.width / 2;
          final inTopHotZone = cursor.dx >= centerX - 240 &&
              cursor.dx <= centerX + 240 &&
              cursor.dy >= monitor.top &&
              cursor.dy <= monitor.top + 10;
          if (inTopHotZone) {
            _outsideTicks = 0;
            await ref
                .read(orbitShellModeProvider.notifier)
                .setMode(OrbitShellMode.expandedStrip);
          } else if (mode == OverlayMode.indicator && !_wasFullscreen) {
            _outsideTicks++;
            // Auto-hide completely when not hovered for ~1.6s (8 * 200ms).
            if (_outsideTicks >= 8) {
              _outsideTicks = 0;
              await bridge.setOverlayMode(OverlayMode.hidden);
            }
          }
        } else if (mode == OverlayMode.strip || mode == OverlayMode.dashboard) {
          final isTopRoute = mounted && (ModalRoute.of(context)?.isCurrent ?? true);
          if (!isTopRoute) {
            _outsideTicks = 0;
            return;
          }
          final bounds = await bridge.getWindowBounds();
          if (!mounted || bounds == null) return;
          final expanded = bounds.inflate(16);
          if (expanded.contains(cursor)) {
            _outsideTicks = 0;
          } else {
            _outsideTicks++;
            // Close dashboard quickly on click/leave (~400ms); keep hover strip ~1.2s.
            final threshold = mode == OverlayMode.dashboard ? 2 : 6;
            if (_outsideTicks >= threshold) {
              _outsideTicks = 0;
              await ref
                  .read(orbitShellModeProvider.notifier)
                  .setMode(OrbitShellMode.collapsedPill);
              await bridge.setOverlayMode(OverlayMode.hidden);
            }
          }
        }
      } catch (e, st) {
        debugPrint('OrbitShell poll tick failed: $e\n$st');
      } finally {
        _pollInFlight = false;
      }
    });

    _metricsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          ref.read(orbitShellModeProvider) !=
              OrbitShellMode.hiddenThirdPartyFullscreen) {
        ref.invalidate(systemMetricsProvider);
      }
    });

    _ideDetectTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted &&
          ref.read(orbitShellModeProvider) !=
              OrbitShellMode.hiddenThirdPartyFullscreen) {
        ref.invalidate(detectedIdesProvider);
      }
    });

    _clipboardTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final text = await ref.read(nativeBridgeProvider).getClipboardText();
      if (text != null && text.trim().isNotEmpty) {
        // Basic secret filter before capturing in-memory only.
        final trimmed = text.trim();
        if (!trimmed.startsWith('AIza') && !trimmed.startsWith('eyJ')) {
          ref.read(ledgeClipboardProvider.notifier).capture(trimmed);
        }
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _metricsTimer?.cancel();
    _ideDetectTimer?.cancel();
    _clipboardTimer?.cancel();
    _hotkeySub?.cancel();
    _hotkeyService?.unregisterAll();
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

  Future<void> _openDashboardAndSettings() async {
    if (!mounted) return;
    await ref
        .read(orbitShellModeProvider.notifier)
        .setMode(OrbitShellMode.dashboardOverlay);
    if (Platform.isWindows) {
      try {
        final window = WindowManager.instance.getCurrent();
        window?.show();
        window?.focus();
      } catch (_) {
        // Non-fatal if window manager handle isn't ready.
      }
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _openSettingsDialog(context);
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
      case 'Open Settings':
        unawaited(_openDashboardAndSettings());
        break;
      case 'Sync Now':
        // Note: 'Sync Now' is currently dead — no matching item is added to the tray menu in main.dart.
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
      content = _DynamicLedgeDashboard(
        enableNativePolling: widget.enableNativePolling,
        highContrast: effectiveHighContrast,
      );
    } else if (shellMode == OrbitShellMode.expandedStrip ||
        overlayMode == OverlayMode.strip) {
      content = _ExpandedPillStrip(
        enableNativePolling: widget.enableNativePolling,
        highContrast: effectiveHighContrast,
        onCollapse: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.collapsedPill),
        onExpandDashboard: () => ref
            .read(orbitShellModeProvider.notifier)
            .setMode(OrbitShellMode.dashboardOverlay),
      );
    } else {
      content = _CollapsedPillIsland(
        highContrast: effectiveHighContrast,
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

// ---------------------------------------------------------------------------
// Settings Dialog Helper (shared by tray menu and dashboard UI)
// ---------------------------------------------------------------------------
final Expando<bool> _settingsDialogOpenByNavigator = Expando<bool>(
  'orbit_settings_dialog_open',
);

/// Opens [SettingsDialog] once per active [Navigator], avoiding duplicate
/// stacked dialogs and returning safely if [context] is unmounted.
Future<void> _openSettingsDialog(BuildContext context) async {
  if (!context.mounted) return;
  final navigator = Navigator.maybeOf(context);
  if (navigator == null) return;
  if (_settingsDialogOpenByNavigator[navigator] == true) return;
  _settingsDialogOpenByNavigator[navigator] = true;
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => const SettingsDialog(),
    );
  } finally {
    _settingsDialogOpenByNavigator[navigator] = false;
  }
}

// ---------------------------------------------------------------------------
// Voice Capture Dialog (preserved intact)
// ---------------------------------------------------------------------------
Future<void> _openVoiceDialog(
  BuildContext context,
  WidgetRef ref, {
  VoiceDestination initialDestination = VoiceDestination.orbitAction,
}) async {
  const captureClient = MethodChannelAudioCaptureClient();
  // Ensure the native window is tall enough before presenting the voice dialog
  // so it never opens into a collapsed/strip viewport (~4-52px tall).
  final currentOverlay = ref.read(overlayModeProvider);
  if (currentOverlay == OverlayMode.hidden ||
      currentOverlay == OverlayMode.indicator ||
      currentOverlay == OverlayMode.strip) {
    await ref
        .read(orbitShellModeProvider.notifier)
        .setMode(OrbitShellMode.dashboardOverlay);
    await WidgetsBinding.instance.endOfFrame;
  }
  if (!context.mounted) return;
  final result = await captureClient.checkAvailability();
  final initialState = switch (result.status) {
    AudioCaptureStatus.permissionDenied => VoiceControlUiState.permissionDenied,
    AudioCaptureStatus.micUnavailable => VoiceControlUiState.micUnavailable,
    AudioCaptureStatus.error => VoiceControlUiState.error,
    AudioCaptureStatus.ok || AudioCaptureStatus.empty => VoiceControlUiState.idle,
  };
  final initialError =
      initialState == VoiceControlUiState.idle ? null : result.message;

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: _VoiceCaptureDialogBody(
            hostContext: context,
            captureClient: captureClient,
            initialState: initialState,
            initialError: initialError,
            initialDestination: initialDestination,
          ),
        ),
      ),
    ),
  );
}

class _VoiceCaptureDialogBody extends ConsumerStatefulWidget {
  final BuildContext hostContext;
  final AudioCaptureClient captureClient;
  final VoiceControlUiState initialState;
  final String? initialError;
  final VoiceDestination initialDestination;

  const _VoiceCaptureDialogBody({
    required this.hostContext,
    required this.captureClient,
    required this.initialState,
    this.initialError,
    required this.initialDestination,
  });

  @override
  ConsumerState<_VoiceCaptureDialogBody> createState() =>
      _VoiceCaptureDialogBodyState();
}

class _VoiceCaptureDialogBodyState
    extends ConsumerState<_VoiceCaptureDialogBody> {
  static const _missingKeyMessage =
      'Add your Gemini API key in Settings to transcribe voice.';

  late final VoiceController _controller;
  late VoiceControlUiState _overrideState;
  bool _hasOverrideState = false;
  String? _overrideError;
  int _sheetNonce = 0;

  @override
  void initState() {
    super.initState();
    _overrideState = widget.initialState;
    _overrideError = widget.initialError;
    _hasOverrideState = widget.initialState != VoiceControlUiState.idle;
    _controller = VoiceController(
      captureClient: widget.captureClient,
      audioService: GeminiAudioService(),
    )..addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {
      _hasOverrideState = false;
      _overrideError = null;
      _sheetNonce++;
    });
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

  Future<void> _startCapture() async {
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
      if (widget.hostContext.mounted) {
        ScaffoldMessenger.of(widget.hostContext).showSnackBar(
          SnackBar(
            content: Text(
              'Prompt copied for ${destination.label} (no live IPC hook attached).',
            ),
          ),
        );
      }
      return;
    }

    if (mounted) Navigator.of(context).pop();
    if (!widget.hostContext.mounted) return;
    final messenger = ScaffoldMessenger.of(widget.hostContext);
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
        if (widget.hostContext.mounted) {
          messenger.showSnackBar(SnackBar(content: Text(execResult.message)));
        }
      } else if (res.text.isNotEmpty && widget.hostContext.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(res.text)));
      }
    } catch (e) {
      if (widget.hostContext.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(redactApiKey(e.toString()))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveState =
        _hasOverrideState ? _overrideState : _controller.state;
    final effectiveError =
        _hasOverrideState ? _overrideError : _controller.errorMessage;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceControlSheet(
          key: ValueKey('voice-sheet-$_sheetNonce-$effectiveState'),
          initialState: effectiveState,
          initialTranscript: _controller.transcript,
          initialDestination: widget.initialDestination,
          errorMessage: effectiveError,
          onReRecord: _startCapture,
          onDiscard: () {
            // dispose() cancels active capture once when the dialog pops.
            Navigator.of(context).pop();
          },
          onConfirmSend: _handleConfirm,
        ),
        const SizedBox(height: OrbitTokens.spaceSm),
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
                onPressed: _startCapture,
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

// ---------------------------------------------------------------------------
// Shared Orbit Island Helpers
// ---------------------------------------------------------------------------
double computeExpandedStripWidth(int runningAiCount, {double maxWidth = 960.0}) {
  final base = switch (runningAiCount) {
    <= 0 => 480.0,
    1 => 640.0,
    2 => 800.0,
    _ => 960.0,
  };
  final minW = maxWidth < 320.0 ? maxWidth : 320.0;
  return base.clamp(minW, maxWidth);
}

void _applyStripRoundRectRgn(
  Window window,
  double logicalW,
  double logicalH,
  double dpr,
) {
  try {
    final rawObj = window.nativeObject;
    if (rawObj.address == 0) return;
    final hwnd = HWND(rawObj.cast());
    final gdi32 = DynamicLibrary.open('gdi32.dll');
    final user32 = DynamicLibrary.open('user32.dll');
    final createRoundRectRgn = gdi32.lookupFunction<
        IntPtr Function(Int32, Int32, Int32, Int32, Int32, Int32),
        int Function(int, int, int, int, int, int)>('CreateRoundRectRgn');
    final setWindowRgn = user32.lookupFunction<
        Int32 Function(IntPtr, IntPtr, Int32),
        int Function(int, int, int)>('SetWindowRgn');
    final w = (logicalW * dpr).round();
    final h = (logicalH * dpr).round();
    final radiusPx = (16 * dpr).round() * 2;
    final rgn = createRoundRectRgn(0, 0, w + 1, h + 1, radiusPx, radiusPx);
    if (rgn != 0) {
      setWindowRgn(hwnd.address, rgn, 1);
    }
  } catch (_) {
    // Non-fatal fallback on unsupported environments.
  }
}

BoxDecoration _ledgeSurfaceDecoration({
  required double radius,
  required bool highContrast,
  bool isPill = false,
}) {
  return BoxDecoration(
    color: _kLedgeBlack,
    borderRadius: BorderRadius.circular(isPill ? 999 : radius),
    border: Border.all(
      color: highContrast ? Colors.white : _kLedgeWhite10,
      width: highContrast ? 2 : 0.5,
    ),
  );
}

Color _ledgeToneColor(OrbitStatusTone tone) => switch (tone) {
      OrbitStatusTone.done => _kLedgeGreen,
      OrbitStatusTone.working => _kLedgeBlue,
      OrbitStatusTone.paused => _kLedgeOrange,
      OrbitStatusTone.awaitingApproval => _kLedgeOrange,
      OrbitStatusTone.error => _kLedgeRed,
      OrbitStatusTone.idle => _kLedgeWhite55,
      OrbitStatusTone.unknown => _kLedgeWhite55,
    };

OrbitStatusTone _ideTone(List<DetectedIdeStatus>? ides, String source) {
  if (ides == null || ides.isEmpty) return OrbitStatusTone.unknown;
  for (final ide in ides) {
    if (ide.source.toLowerCase() == source) {
      if (ide.isRunning &&
          ide.state == AgenticTaskState.idle &&
          ide.label == 'Running') {
        return OrbitStatusTone.idle;
      }
      return switch (ide.state) {
        AgenticTaskState.working => OrbitStatusTone.working,
        AgenticTaskState.awaitingApproval => OrbitStatusTone.awaitingApproval,
        AgenticTaskState.done => OrbitStatusTone.done,
        AgenticTaskState.idle => OrbitStatusTone.idle,
        AgenticTaskState.error => OrbitStatusTone.error,
        AgenticTaskState.unknown => OrbitStatusTone.unknown,
      };
    }
  }
  return OrbitStatusTone.unknown;
}

String _ideShortLabel(String source) => switch (source) {
      'antigravity' => 'Antigravity',
      'claude_desktop' => 'Claude',
      'chatgpt_desktop' => 'ChatGPT',
      _ => source,
    };

String _ideStatusLabel(DetectedIdeStatus ide, OrbitStatusTone tone) {
  if (ide.isRunning && ide.label == 'Running') return 'Running';
  return tone.label;
}

LedgeStatsSnapshot _buildStatsSnapshot(
  SystemMetricsSnapshot? metrics,
  PowerStatus? power,
) {
  final hasRam = metrics?.ramUsedGb != null && metrics?.ramTotalGb != null;
  final hasGpu = metrics?.gpuAvailable == true && metrics?.gpuPercent != null;
  final hasPower = power?.isAvailable == true;
  return LedgeStatsSnapshot(
    memoryPercent: metrics?.ramPercent,
    memoryDetail: hasRam
        ? '${metrics!.ramUsedGb!.toStringAsFixed(1)} / ${metrics.ramTotalGb!.toStringAsFixed(1)} GB'
        : null,
    cpuPercent: metrics?.cpuPercent,
    cpuDetail: metrics?.cpuPercent != null ? 'Live CPU' : null,
    gpuPercent: hasGpu ? metrics!.gpuPercent : null,
    gpuDetail: hasGpu ? 'Active GPU' : 'No sensor data',
    powerPercent: hasPower ? power!.batteryPercent?.toDouble() : null,
    powerDetail: hasPower
        ? (power!.isOnAc ? 'AC Charging' : 'On Battery')
        : 'Unavailable',
    onCharging: hasPower ? power!.isOnAc : null,
  );
}

// Secondary activity indicator for the 32×32 circular bubble (DESIGN.md).
class _SecondaryActivityInfo {
  final IconData icon;
  final Color color;
  final String tooltip;
  final bool opensAiTab;

  const _SecondaryActivityInfo({
    required this.icon,
    required this.color,
    required this.tooltip,
    this.opensAiTab = false,
  });
}

_SecondaryActivityInfo? _resolveSecondaryActivity({
  required bool hasMedia,
  required bool isPlaying,
  required List<DetectedIdeStatus> runningAi,
  required bool onCharging,
}) {
  if (runningAi.isNotEmpty && hasMedia) {
    final primary = runningAi.first;
    final tone = _ideTone(runningAi, primary.source);
    final isAwaiting = primary.state == AgenticTaskState.awaitingApproval;
    return _SecondaryActivityInfo(
      icon: isAwaiting ? Icons.shield_outlined : Icons.auto_awesome,
      color: _ledgeToneColor(tone),
      tooltip: '${_ideShortLabel(primary.source)}: ${_ideStatusLabel(primary, tone)}',
      opensAiTab: !isAwaiting,
    );
  }
  if (runningAi.length >= 2) {
    final secondary = runningAi[1];
    final tone = _ideTone(runningAi, secondary.source);
    return _SecondaryActivityInfo(
      icon: secondary.state == AgenticTaskState.awaitingApproval
          ? Icons.shield_outlined
          : Icons.bolt,
      color: _ledgeToneColor(tone),
      tooltip:
          '${_ideShortLabel(secondary.source)}: ${_ideStatusLabel(secondary, tone)}',
    );
  }
  if (hasMedia && isPlaying) {
    return const _SecondaryActivityInfo(
      icon: Icons.bolt_rounded,
      color: _kLedgeGreen,
      tooltip: 'Active media session',
    );
  }
  if (onCharging) {
    return const _SecondaryActivityInfo(
      icon: Icons.battery_charging_full,
      color: _kLedgeGreen,
      tooltip: 'Charging on AC',
    );
  }
  return null;
}

class _SecondaryActivityBubble extends StatelessWidget {
  final _SecondaryActivityInfo info;
  final bool highContrast;
  final VoidCallback onTap;

  const _SecondaryActivityBubble({
    required this.info,
    required this.highContrast,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: info.tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: _kLedgeBlack,
            shape: BoxShape.circle,
            border: Border.all(
              color: highContrast ? Colors.white : _kLedgeWhite10,
              width: highContrast ? 2 : 0.5,
            ),
          ),
          child: Center(
            child: Icon(info.icon, size: 15, color: info.color),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// State 01: Collapsed Floating Pill Island (Pitch-Black Dynamic Island)
// ---------------------------------------------------------------------------
class _CollapsedPillIsland extends ConsumerWidget {
  final bool highContrast;
  final VoidCallback onExpandStrip;
  final VoidCallback onOpenDashboard;

  const _CollapsedPillIsland({
    required this.highContrast,
    required this.onExpandStrip,
    required this.onOpenDashboard,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(systemMetricsProvider).value;
    final ides = ref.watch(detectedIdesProvider).value;
    final power = ref.watch(powerStatusProvider).value;
    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);

    final hasMedia = spotifyState.currentTrack != null || smtc.hasTrack;
    final isPlaying = spotifyState.currentTrack?.isPlaying ?? smtc.isPlaying;
    final runningAi = (ides ?? const <DetectedIdeStatus>[])
        .where((i) => i.isRunning)
        .toList();

    final cpuLabel = metrics?.cpuPercent != null
        ? 'CPU ${metrics!.cpuPercent!.round()}%'
        : 'CPU --';
    final ramLabel = metrics?.ramPercent != null
        ? 'RAM ${metrics!.ramPercent!.round()}%'
        : 'RAM --';

    final secondary = _resolveSecondaryActivity(
      hasMedia: hasMedia,
      isPlaying: isPlaying,
      runningAi: runningAi,
      onCharging: power?.isAvailable == true && power!.isOnAc,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MouseRegion(
        onEnter: (_) => onExpandStrip(),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: GestureDetector(
                  onTap: onExpandStrip,
                  onDoubleTap: onOpenDashboard,
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: _ledgeSurfaceDecoration(
                      radius: 18,
                      highContrast: highContrast,
                      isPill: true,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (hasMedia) ...[
                            OrbitAlbumArt(
                              smtcThumbnail: smtc.thumbnail,
                              spotifyArtUrl:
                                  spotifyState.currentTrack?.albumArtUrl,
                              size: 20,
                              borderRadius: 5,
                              iconSize: 11,
                            ),
                            const SizedBox(width: 6),
                            LedgeMusicBars(
                              isPlaying: isPlaying,
                              color: isPlaying ? _kLedgeBlue : _kLedgeWhite55,
                              height: 12,
                            ),
                            const SizedBox(width: 8),
                          ] else ...[
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: _kLedgeBlue,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 7),
                          ],
                          _PillStatChip(text: cpuLabel),
                          const SizedBox(width: 4),
                          _PillStatChip(text: ramLabel),
                          if (runningAi.isNotEmpty) ...[
                            const SizedBox(width: 7),
                            for (var i = 0; i < runningAi.length && i < 3; i++) ...[
                              if (i > 0) const SizedBox(width: 4),
                              _TinyStatusDot(
                                tone: _ideTone(ides, runningAi[i].source),
                                tooltip:
                                    '${_ideShortLabel(runningAi[i].source)}: ${_ideStatusLabel(runningAi[i], _ideTone(ides, runningAi[i].source))}',
                              ),
                            ],
                          ],
                          const SizedBox(width: 8),
                          const Text(
                            'Ctrl+Space',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: _kLedgeWhite55,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (secondary != null) ...[
                const SizedBox(width: 6),
                _SecondaryActivityBubble(
                  info: secondary,
                  highContrast: highContrast,
                  onTap: () {
                    if (secondary.opensAiTab) {
                      ref
                          .read(requestedLedgeTabProvider.notifier)
                          .request('ai');
                    }
                    onOpenDashboard();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PillStatChip extends StatelessWidget {
  final String text;

  const _PillStatChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: _kLedgeWhite08,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: OrbitTokens.tabularStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// State 02: Expanded Top-Edge Quick-Access Strip (dynamic width + bubble)
// ---------------------------------------------------------------------------
class _ExpandedPillStrip extends ConsumerStatefulWidget {
  final VoidCallback onCollapse;
  final VoidCallback onExpandDashboard;
  final bool enableNativePolling;
  final bool highContrast;

  const _ExpandedPillStrip({
    required this.onCollapse,
    required this.onExpandDashboard,
    this.enableNativePolling = true,
    this.highContrast = false,
  });

  @override
  ConsumerState<_ExpandedPillStrip> createState() => _ExpandedPillStripState();
}

class _ExpandedPillStripState extends ConsumerState<_ExpandedPillStrip> {
  double? _lastAppliedWidth;

  Future<void> _syncStripWindowWidth(int runningAiCount, bool hasBubble) async {
    if (!mounted || !widget.enableNativePolling || !Platform.isWindows) return;
    if (ref.read(overlayModeProvider) != OverlayMode.strip) return;

    final bridge = ref.read(nativeBridgeProvider);
    final physicalRect = await bridge.getPrimaryMonitorBounds();
    if (!mounted || ref.read(overlayModeProvider) != OverlayMode.strip) return;

    double dpr = 1.0;
    try {
      final views = PlatformDispatcher.instance.views;
      if (views.isNotEmpty && views.first.devicePixelRatio > 0) {
        dpr = views.first.devicePixelRatio;
      }
    } catch (_) {}

    final logicalMonitor = Rect.fromLTWH(
      physicalRect.left / dpr,
      physicalRect.top / dpr,
      physicalRect.width / dpr,
      physicalRect.height / dpr,
    );
    final maxStripW = (logicalMonitor.width - 32).clamp(320.0, 1000.0);
    final extraBubble = hasBubble ? 38.0 : 0.0;
    final targetWidth = (computeExpandedStripWidth(
              runningAiCount,
              maxWidth: maxStripW,
            ) +
            extraBubble)
        .clamp(320.0, maxStripW);

    if (_lastAppliedWidth != null &&
        (_lastAppliedWidth! - targetWidth).abs() < 1.0) {
      return;
    }

    final window = WindowManager.instance.getCurrent();
    if (window == null) return;

    final height = OrbitOverlayWindowSizes.expandedStrip.height
        .clamp(0.0, logicalMonitor.height);
    final left = logicalMonitor.left + (logicalMonitor.width - targetWidth) / 2;
    final top = logicalMonitor.top + 6;

    window.setSize(Size(targetWidth, height).toNative(), false);
    window.position = Offset(left, top).toNative();
    _applyStripRoundRectRgn(window, targetWidth, height, dpr);
    _lastAppliedWidth = targetWidth;
  }

  @override
  Widget build(BuildContext context) {
    final metrics = ref.watch(systemMetricsProvider).value;
    final ides = ref.watch(detectedIdesProvider).value;
    final power = ref.watch(powerStatusProvider).value;
    final overlayMode = ref.watch(overlayModeProvider);

    final cpu =
        metrics?.cpuPercent != null ? '${metrics!.cpuPercent!.round()}%' : '--';
    final ram =
        metrics?.ramPercent != null ? '${metrics!.ramPercent!.round()}%' : '--';
    final gpu = (metrics?.gpuAvailable == true && metrics?.gpuPercent != null)
        ? '${metrics!.gpuPercent!.round()}%'
        : 'N/A';

    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final focusTimer = ref.watch(focusTimerProvider);
    final hasMedia = spotifyState.currentTrack != null || smtc.hasTrack;
    final isPlayingNow = spotifyState.currentTrack?.isPlaying ?? smtc.isPlaying;
    final mediaLabel = spotifyState.currentTrack != null
        ? spotifyState.currentTrack!.title
        : (smtc.hasTrack ? smtc.title : 'No active media');
    final mediaAlbum = spotifyState.currentTrack != null
        ? spotifyState.currentTrack!.album
        : smtc.album;

    final runningAi = (ides ?? const <DetectedIdeStatus>[])
        .where((i) => i.isRunning)
        .toList();

    final secondary = _resolveSecondaryActivity(
      hasMedia: hasMedia,
      isPlaying: isPlayingNow,
      runningAi: runningAi,
      onCharging: power?.isAvailable == true && power!.isOnAc,
    );

    if (widget.enableNativePolling &&
        Platform.isWindows &&
        overlayMode == OverlayMode.strip) {
      final count = runningAi.length;
      final hasBubble = secondary != null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncStripWindowWidth(count, hasBubble);
      });
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Container(
                height: 58,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: _ledgeSurfaceDecoration(
                  radius: 29,
                  highContrast: widget.highContrast,
                  isPill: true,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OrbitAlbumArt(
                        smtcThumbnail: smtc.thumbnail,
                        spotifyArtUrl: spotifyState.currentTrack?.albumArtUrl,
                        size: 34,
                        borderRadius: 8,
                        iconSize: 16,
                      ),
                      const SizedBox(width: 8),
                      LedgeMusicBars(
                        isPlaying: isPlayingNow,
                        color: isPlayingNow ? _kLedgeBlue : _kLedgeWhite55,
                        height: 14,
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mediaLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            if (mediaAlbum.isNotEmpty)
                              Text(
                                mediaAlbum,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: _kLedgeWhite55,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Previous track',
                        icon: const Icon(
                          Icons.skip_previous,
                          size: 16,
                          color: Colors.white,
                        ),
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        padding: EdgeInsets.zero,
                        onPressed: () async {
                          if (spotifyState.isConnected &&
                              spotifyState.currentTrack != null) {
                            await ref
                                .read(spotifyProvider.notifier)
                                .previousTrack();
                          } else if (!await ref
                              .read(smtcProvider.notifier)
                              .previousTrack()) {
                            await ref
                                .read(nativeBridgeProvider)
                                .sendMediaAction(MediaControlAction.previous);
                          }
                        },
                      ),
                      IconButton(
                        tooltip: 'Play / Pause media',
                        icon: Icon(
                          isPlayingNow ? Icons.pause : Icons.play_arrow,
                          size: 18,
                          color: Colors.white,
                        ),
                        constraints:
                            const BoxConstraints(minWidth: 28, minHeight: 28),
                        padding: EdgeInsets.zero,
                        onPressed: () async {
                          if (spotifyState.isConnected &&
                              spotifyState.currentTrack != null) {
                            await ref
                                .read(spotifyProvider.notifier)
                                .togglePlayPause();
                          } else if (!await ref
                              .read(smtcProvider.notifier)
                              .togglePlayPause()) {
                            await ref
                                .read(nativeBridgeProvider)
                                .sendMediaAction(MediaControlAction.playPause);
                          }
                        },
                      ),
                      IconButton(
                        tooltip: 'Next track',
                        icon: const Icon(
                          Icons.skip_next,
                          size: 16,
                          color: Colors.white,
                        ),
                        constraints:
                            const BoxConstraints(minWidth: 26, minHeight: 26),
                        padding: EdgeInsets.zero,
                        onPressed: () async {
                          if (spotifyState.isConnected &&
                              spotifyState.currentTrack != null) {
                            await ref
                                .read(spotifyProvider.notifier)
                                .nextTrack();
                          } else if (!await ref
                              .read(smtcProvider.notifier)
                              .nextTrack()) {
                            await ref
                                .read(nativeBridgeProvider)
                                .sendMediaAction(MediaControlAction.next);
                          }
                        },
                      ),
                      if (focusTimer.isActive) ...[
                        const _StripDivider(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: _kLedgeOrange.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _kLedgeOrange.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                focusTimer.mode == 'stopwatch'
                                    ? Icons.timer_outlined
                                    : Icons.hourglass_bottom_rounded,
                                size: 12,
                                color: _kLedgeOrange,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '${focusTimer.shortLabel} ${focusTimer.formattedTime}',
                                style: OrbitTokens.tabularStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: _kLedgeOrange,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const _StripDivider(),
                      _MetricChip(label: 'CPU', value: cpu),
                      const SizedBox(width: 5),
                      _MetricChip(label: 'RAM', value: ram),
                      const SizedBox(width: 5),
                      _MetricChip(label: 'GPU', value: gpu),
                      if (runningAi.isNotEmpty) ...[
                        const _StripDivider(),
                        for (final ide in runningAi) ...[
                          _StripStatusPill(
                            label: _ideShortLabel(ide.source),
                            statusText: _ideStatusLabel(
                              ide,
                              _ideTone(ides, ide.source),
                            ),
                            tone: _ideTone(ides, ide.source),
                          ),
                          const SizedBox(width: 5),
                        ],
                      ],
                      const _StripDivider(),
                      Tooltip(
                        message: 'Open Dashboard',
                        child: InkWell(
                          onTap: widget.onExpandDashboard,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: const BoxDecoration(
                              color: _kLedgeBlue,
                              shape: BoxShape.circle,
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.open_in_full,
                                size: 14,
                                color: Colors.white,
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
            if (secondary != null) ...[
              const SizedBox(width: 6),
              _SecondaryActivityBubble(
                info: secondary,
                highContrast: widget.highContrast,
                onTap: () {
                  if (secondary.opensAiTab) {
                    ref.read(requestedLedgeTabProvider.notifier).request('ai');
                  }
                  widget.onExpandDashboard();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StripDivider extends StatelessWidget {
  final double height;
  final double margin;

  const _StripDivider({this.height = 22, this.margin = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: height,
      margin: EdgeInsets.symmetric(horizontal: margin),
      color: _kLedgeWhite10,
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: _kLedgeWhite08,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: _kLedgeWhite55,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            value,
            style: OrbitTokens.tabularStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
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
    final c = _ledgeToneColor(tone);
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
      ),
    );
  }
}

class _StripStatusPill extends StatelessWidget {
  final String label;
  final String? statusText;
  final OrbitStatusTone tone;

  const _StripStatusPill({
    required this.label,
    required this.tone,
    this.statusText,
  });

  @override
  Widget build(BuildContext context) {
    final c = _ledgeToneColor(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            '$label · ${statusText ?? tone.label}',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// State 03: Unified Orbit Island Nook + Elongated Home (OverlayMode.dashboard)
// ---------------------------------------------------------------------------
class _DynamicLedgeDashboard extends ConsumerStatefulWidget {
  final bool enableNativePolling;
  final bool highContrast;

  const _DynamicLedgeDashboard({
    required this.enableNativePolling,
    required this.highContrast,
  });

  @override
  ConsumerState<_DynamicLedgeDashboard> createState() =>
      _DynamicLedgeDashboardState();
}

class _DynamicLedgeDashboardState
    extends ConsumerState<_DynamicLedgeDashboard> {
  _LedgeTab _activeTab = _LedgeTab.home;
  bool _elongated = true;

  List<LocalPortEntry> _ports = const [];
  List<GitRepoEntry> _gitRepos = const [];
  final _gitPathCtrl = TextEditingController();
  final _trayPathCtrl = TextEditingController();
  Timer? _portsTimer;
  Timer? _gitTimer;

  @override
  void initState() {
    super.initState();
    _refreshPorts();
    _detectEditorRepos(notify: false);
    _portsTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) _refreshPorts();
    });
    _gitTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _detectEditorRepos();
    });
    final pendingTab = ref.read(requestedLedgeTabProvider);
    if (pendingTab != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _consumeRequestedTab(ref.read(requestedLedgeTabProvider));
      });
    }
  }

  void _consumeRequestedTab(String? requested) {
    if (requested == null || !mounted) return;
    final target = switch (requested) {
      'ai' => _LedgeTab.ai,
      'tray' => _LedgeTab.tray,
      'clipboard' => _LedgeTab.clipboard,
      'notes' => _LedgeTab.notes,
      'stats' => _LedgeTab.stats,
      'grid' => _LedgeTab.grid,
      'home' => _LedgeTab.home,
      _ => null,
    };
    if (target != null && _activeTab != target) {
      setState(() => _activeTab = target);
    }
    ref.read(requestedLedgeTabProvider.notifier).clear();
  }

  @override
  void dispose() {
    _portsTimer?.cancel();
    _gitTimer?.cancel();
    _gitPathCtrl.dispose();
    _trayPathCtrl.dispose();
    super.dispose();
  }

  void _refreshPorts() {
    if (!mounted) return;
    setState(() {
      _ports = scanLoopbackListeningPorts();
    });
  }

  void _addGitRepo(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return;
    final entry = readLocalGitRepoReadOnly(trimmed);
    setState(() {
      _gitRepos = [
        ..._gitRepos.where((r) => r.path.toLowerCase() != entry.path.toLowerCase()),
        entry,
      ];
    });
  }

  void _removeGitRepo(String rawPath) {
    setState(() {
      _gitRepos = _gitRepos
          .where((r) => r.path.toLowerCase() != rawPath.toLowerCase())
          .toList();
    });
  }

  void _detectEditorRepos({bool notify = true}) {
    final found = detectRecentEditorRepos();
    if (found.isEmpty) return;
    final map = {for (final r in _gitRepos) r.path.toLowerCase(): r};
    for (final path in found) {
      map[path.toLowerCase()] = readLocalGitRepoReadOnly(path);
    }
    final next = map.values.toList();
    if (notify && mounted) {
      setState(() => _gitRepos = next);
    } else {
      _gitRepos = next;
    }
  }

  Future<void> _promptAddTrayFile() async {
    if (Platform.isWindows) {
      try {
        final selected = await _pickTrayFileNative();
        if (selected != null && selected.trim().isNotEmpty) {
          ref.read(ledgeTrayProvider.notifier).addPath(selected.trim());
        }
        return;
      } catch (_) {
        // Fall back to manual path dialog if native picker fails.
      }
    }
    if (!mounted) return;
    await _promptAddTrayFileManual();
  }

  Future<void> _promptAddTrayFileManual() async {
    _trayPathCtrl.clear();
    final path = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _kLedgeBlack,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: _kLedgeWhite18, width: 0.75),
        ),
        title: const Text(
          'Add File Link to Tray',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: _trayPathCtrl,
          autofocus: true,
          style: const TextStyle(fontSize: 12.5, color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'C:\\path\\to\\file.ext',
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.of(dialogCtx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _kLedgeBlue,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(_trayPathCtrl.text),
            child: const Text('Add Link'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (path != null && path.trim().isNotEmpty) {
      ref.read(ledgeTrayProvider.notifier).addPath(path);
    }
  }

  List<LedgeLauncherTile> _buildLauncherTiles(
    BuildContext context,
    SystemMetricsSnapshot? metrics,
    PowerStatus? power,
  ) {
    final mixer = ref.watch(ambientMixerProvider);
    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final mediaPlaying = spotifyState.currentTrack?.isPlaying ?? smtc.isPlaying;

    return [
      LedgeLauncherTile(
        id: 'timer',
        label: 'Timer',
        icon: Icons.timer_outlined,
        tint: _kLedgeOrange,
        onTap: () => setState(() => _activeTab = _LedgeTab.home),
      ),
      LedgeLauncherTile(
        id: 'notes',
        label: 'Notes',
        icon: Icons.note_alt_outlined,
        tint: _kLedgeYellow,
        onTap: () => setState(() => _activeTab = _LedgeTab.notes),
      ),
      LedgeLauncherTile(
        id: 'tray',
        label: 'Tray',
        icon: Icons.inbox_outlined,
        tint: _kLedgeBlue,
        isActive: ref.watch(ledgeTrayProvider).isNotEmpty,
        onTap: () => setState(() => _activeTab = _LedgeTab.tray),
      ),
      LedgeLauncherTile(
        id: 'clipboard',
        label: 'Clipboard',
        icon: Icons.content_paste_outlined,
        tint: _kLedgeBlue,
        isActive: ref.watch(ledgeClipboardProvider).isNotEmpty,
        onTap: () => setState(() => _activeTab = _LedgeTab.clipboard),
      ),
      LedgeLauncherTile(
        id: 'stats',
        label: 'Stats',
        icon: Icons.speed_outlined,
        tint: _kLedgeGreen,
        isActive: metrics?.cpuPercent != null,
        onTap: () => setState(() => _activeTab = _LedgeTab.stats),
      ),
      LedgeLauncherTile(
        id: 'voice',
        label: 'Voice AI',
        icon: Icons.mic_none_rounded,
        tint: _kLedgeOrange,
        activeDotColor: _kLedgeOrange,
        onTap: () => _openVoiceDialog(context, ref),
      ),
      LedgeLauncherTile(
        id: 'music',
        label: 'Music',
        icon: Icons.graphic_eq_rounded,
        tint: _kLedgeGreen,
        isActive: mediaPlaying,
        onTap: () async {
          if (spotifyState.isConnected && spotifyState.currentTrack != null) {
            await ref.read(spotifyProvider.notifier).togglePlayPause();
          } else if (!await ref.read(smtcProvider.notifier).togglePlayPause()) {
            await ref
                .read(nativeBridgeProvider)
                .sendMediaAction(MediaControlAction.playPause);
          }
        },
      ),
      LedgeLauncherTile(
        id: 'ambient',
        label: 'Ambient',
        icon: Icons.water_drop_outlined,
        tint: _kLedgeBlue,
        isActive: mixer.isPlaying,
        onTap: () => ref.read(ambientMixerProvider.notifier).toggleMaster(),
      ),
      LedgeLauncherTile(
        id: 'fullscreen',
        label: 'Full-Screen',
        icon: Icons.fullscreen_rounded,
        tint: _kLedgeYellow,
        isActive: power?.isOnAc == true,
        onTap: () {
          ref.read(layoutModeProvider.notifier).setMode(LayoutMode.fullscreen);
          ref
              .read(orbitShellModeProvider.notifier)
              .setMode(OrbitShellMode.fullScreenWorkspace);
        },
      ),
      LedgeLauncherTile(
        id: 'settings',
        label: 'Settings',
        icon: Icons.settings_outlined,
        tint: _kLedgeWhite55,
        onTap: () => _openSettingsDialog(context),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(requestedLedgeTabProvider, (_, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _consumeRequestedTab(next);
        });
      }
    });

    final metrics = ref.watch(systemMetricsProvider).value;
    final power = ref.watch(powerStatusProvider).value;
    final sync = ref.watch(syncProvider);
    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final wp = ref.watch(wallpaperControllerProvider);
    final a11y = ref.watch(accessibilityOverridesProvider);
    final onBattery = power != null && power.isAvailable && !power.isOnAc;
    final reducedMotion = a11y.reducedMotion ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    final isPlaying = spotifyState.currentTrack?.isPlaying ?? smtc.isPlaying;
    final statsSnapshot = _buildStatsSnapshot(metrics, power);

    final useElongatedHome = _elongated && _activeTab == _LedgeTab.home;
    final maxShellWidth =
        useElongatedHome ? 1240.0 : (_activeTab == _LedgeTab.ai ? 640.0 : 560.0);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxShellWidth),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              decoration: _ledgeSurfaceDecoration(
                radius: useElongatedHome ? 30 : 34,
                highContrast: widget.highContrast,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  // Shared live background matching Full-Screen Mode, auto-resized to Dashboard bounds.
                  if (wp.hasImageWallpaper && !widget.highContrast)
                    Positioned.fill(
                      child: Image.file(
                        File(wp.selectedPath!),
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        alignment: Alignment.center,
                        errorBuilder: (_, _, _) => OrbitBackdrop(
                          animate: widget.enableNativePolling,
                          onBattery: onBattery,
                          reducedMotion: reducedMotion,
                          intensity: 0.72,
                        ),
                      ),
                    )
                  else
                    Positioned.fill(
                      child: OrbitBackdrop(
                        animate: widget.enableNativePolling,
                        onBattery: onBattery,
                        reducedMotion: reducedMotion,
                        intensity: widget.highContrast ? 0.0 : 0.72,
                      ),
                    ),
                  if (!widget.highContrast)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(
                              alpha: wp.hasImageWallpaper ? 0.56 : 0.36,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top Tab Strip (Orbit Island layout: NO search pill, NO Agentic Hub card)
                  _LedgeTopTabStrip(
                    activeTab: _activeTab,
                    elongated: _elongated,
                    isPlaying: isPlaying,
                    syncPending: sync.pendingCount,
                    syncing: sync.syncing,
                    onSelectTab: (tab) => setState(() => _activeTab = tab),
                    onToggleElongated: () =>
                        setState(() => _elongated = !_elongated),
                    onVoiceTap: () => _openVoiceDialog(context, ref),
                    onFullscreenTap: () {
                      ref
                          .read(layoutModeProvider.notifier)
                          .setMode(LayoutMode.fullscreen);
                      ref
                          .read(orbitShellModeProvider.notifier)
                          .setMode(OrbitShellMode.fullScreenWorkspace);
                    },
                    onSettingsTap: () => _openSettingsDialog(context),
                    onCollapseTap: () => ref
                        .read(orbitShellModeProvider.notifier)
                        .setMode(OrbitShellMode.collapsedPill),
                    onSyncTap: sync.syncing
                        ? null
                        : () => ref.read(syncProvider.notifier).syncNow(),
                  ),
                  const Divider(height: 1, thickness: 1, color: _kLedgeWhite10),

                  // Dynamic body view
                  Flexible(
                    child: switch (_activeTab) {
                      _LedgeTab.home when _elongated => _ElongatedHomeBody(
                          statsSnapshot: statsSnapshot,
                          isPlaying: isPlaying,
                          ports: _ports,
                          gitRepos: _gitRepos,
                          gitPathCtrl: _gitPathCtrl,
                          onAddGitRepo: _addGitRepo,
                          onRemoveGitRepo: _removeGitRepo,
                          onDetectRepos: _detectEditorRepos,
                          onRefreshPorts: _refreshPorts,
                          onCopyUrl: (url) =>
                              Clipboard.setData(ClipboardData(text: url)),
                          onOpenUrl: (url) => ref
                              .read(nativeBridgeProvider)
                              .launchTarget(type: 'url', target: url),
                        ),
                      _LedgeTab.home => _CompactHomeNook(
                          isPlaying: isPlaying,
                          statsSnapshot: statsSnapshot,
                          onOpenStats: () =>
                              setState(() => _activeTab = _LedgeTab.stats),
                          onOpenNotes: () =>
                              setState(() => _activeTab = _LedgeTab.notes),
                        ),
                      _LedgeTab.tray => LedgeTrayView(
                          onAddFile: _promptAddTrayFile,
                          onOpenItem: (item) => ref
                              .read(nativeBridgeProvider)
                              .launchTarget(type: 'file', target: item.path),
                        ),
                      _LedgeTab.clipboard => LedgeClipboardView(
                          onCopy: (item) {
                            Clipboard.setData(ClipboardData(text: item.text));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied to clipboard'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                        ),
                      _LedgeTab.ai => const SizedBox(
                          height: 360,
                          child: Padding(
                            padding: EdgeInsets.all(14),
                            child: _LedgeSectionColumn(
                              title: 'ORBIT AI',
                              accent: _kLedgeBlue,
                              child: AiCompanionWidget(),
                            ),
                          ),
                        ),
                      _LedgeTab.notes => SizedBox(
                          height: 190,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _kLedgeWhite08,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const NotesWidget(),
                            ),
                          ),
                        ),
                      _LedgeTab.stats => LedgeStatsView(snapshot: statsSnapshot),
                      _LedgeTab.grid => LedgeLauncherGrid(
                          tiles: _buildLauncherTiles(context, metrics, power),
                        ),
                    },
                  ),
                  ],
                ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Top Tab Strip
// ---------------------------------------------------------------------------
class _LedgeTopTabStrip extends StatelessWidget {
  final _LedgeTab activeTab;
  final bool elongated;
  final bool isPlaying;
  final int syncPending;
  final bool syncing;
  final ValueChanged<_LedgeTab> onSelectTab;
  final VoidCallback onToggleElongated;
  final VoidCallback onVoiceTap;
  final VoidCallback onFullscreenTap;
  final VoidCallback onSettingsTap;
  final VoidCallback onCollapseTap;
  final VoidCallback? onSyncTap;

  const _LedgeTopTabStrip({
    required this.activeTab,
    required this.elongated,
    required this.isPlaying,
    required this.syncPending,
    required this.syncing,
    required this.onSelectTab,
    required this.onToggleElongated,
    required this.onVoiceTap,
    required this.onFullscreenTap,
    required this.onSettingsTap,
    required this.onCollapseTap,
    required this.onSyncTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      color: _kLedgeBlack,
      child: Row(
        children: [
          // Brand mark ('Orbit' anchor for test compatibility)
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: isPlaying ? _kLedgeGreen : _kLedgeBlue,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          const Text(
            'Orbit',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.2,
            ),
          ),
          const _StripDivider(height: 16, margin: 10),

          // Left tabs: Home, Tray, Clipboard
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LedgeTabPill(
                    icon: Icons.home_rounded,
                    label: 'Home',
                    selected: activeTab == _LedgeTab.home,
                    onTap: () => onSelectTab(_LedgeTab.home),
                  ),
                  const SizedBox(width: 4),
                  _LedgeTabPill(
                    icon: Icons.inbox_rounded,
                    label: 'Tray',
                    selected: activeTab == _LedgeTab.tray,
                    onTap: () => onSelectTab(_LedgeTab.tray),
                  ),
                  const SizedBox(width: 4),
                  _LedgeTabPill(
                    icon: Icons.content_paste_rounded,
                    label: 'Clipboard',
                    selected: activeTab == _LedgeTab.clipboard,
                    onTap: () => onSelectTab(_LedgeTab.clipboard),
                  ),
                  const SizedBox(width: 4),
                  _LedgeTabPill(
                    icon: Icons.auto_awesome,
                    label: 'AI',
                    selected: activeTab == _LedgeTab.ai,
                    onTap: () => onSelectTab(_LedgeTab.ai),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 8),

          // Right controls: Notes, Voice, Grid, Elongated/Compact, Full-Screen, Settings, Collapse
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (syncPending > 0 || syncing) ...[
                _LedgeIconAction(
                  icon: syncing ? Icons.sync : Icons.cloud_upload_outlined,
                  tooltip: syncing ? 'Syncing…' : 'Sync ($syncPending pending)',
                  active: false,
                  tint: _kLedgeBlue,
                  onTap: onSyncTap,
                ),
                const SizedBox(width: 2),
              ],
              _LedgeIconAction(
                icon: Icons.note_alt_outlined,
                tooltip: 'Notes',
                active: activeTab == _LedgeTab.notes,
                onTap: () => onSelectTab(_LedgeTab.notes),
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: Icons.mic_none_rounded,
                tooltip: 'Voice Control',
                active: false,
                tint: _kLedgeOrange,
                onTap: onVoiceTap,
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: Icons.grid_view_rounded,
                tooltip: 'Launcher Grid (5×2)',
                active: activeTab == _LedgeTab.grid,
                onTap: () => onSelectTab(_LedgeTab.grid),
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: elongated
                    ? Icons.view_compact_outlined
                    : Icons.view_stream_outlined,
                tooltip: elongated
                    ? 'Switch to Compact Nook (560px)'
                    : 'Switch to Elongated Home (1240px)',
                active: elongated,
                onTap: onToggleElongated,
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: Icons.fullscreen_rounded,
                tooltip: 'Enter Full-Screen Mode',
                active: false,
                onTap: onFullscreenTap,
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: Icons.settings_outlined,
                tooltip: 'Settings & Account',
                active: false,
                onTap: onSettingsTap,
              ),
              const SizedBox(width: 2),
              _LedgeIconAction(
                icon: Icons.keyboard_arrow_up_rounded,
                tooltip: 'Collapse to Pill',
                active: false,
                onTap: onCollapseTap,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LedgeTabPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LedgeTabPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: selected ? 10 : 8,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: selected ? _kLedgeWhite18 : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? Colors.white : _kLedgeWhite55,
              ),
              if (selected) ...[
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LedgeIconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final Color? tint;
  final VoidCallback? onTap;

  const _LedgeIconAction({
    required this.icon,
    required this.tooltip,
    required this.active,
    this.tint,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? (tint ?? _kLedgeBlue) : (tint ?? _kLedgeWhite55);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: active ? _kLedgeWhite18 : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 15, color: color),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Elongated Home Tab (default wide hairline-divided strip, up to 1240px)
// ---------------------------------------------------------------------------
class _ElongatedHomeBody extends StatelessWidget {
  final LedgeStatsSnapshot statsSnapshot;
  final bool isPlaying;
  final List<LocalPortEntry> ports;
  final List<GitRepoEntry> gitRepos;
  final TextEditingController gitPathCtrl;
  final ValueChanged<String> onAddGitRepo;
  final ValueChanged<String> onRemoveGitRepo;
  final VoidCallback onDetectRepos;
  final VoidCallback onRefreshPorts;
  final ValueChanged<String> onCopyUrl;
  final ValueChanged<String> onOpenUrl;

  const _ElongatedHomeBody({
    required this.statsSnapshot,
    required this.isPlaying,
    required this.ports,
    required this.gitRepos,
    required this.gitPathCtrl,
    required this.onAddGitRepo,
    required this.onRemoveGitRepo,
    required this.onDetectRepos,
    required this.onRefreshPorts,
    required this.onCopyUrl,
    required this.onOpenUrl,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Top horizontal hairline-divided strip: Music | Timer | Tasks | Notes | Stats
          SizedBox(
            height: 315,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 1180) {
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      height: 315,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 245,
                            child: _MusicSection(isPlaying: isPlaying),
                          ),
                          const _VerticalHairline(),
                          const SizedBox(
                            width: 215,
                            child: _LedgeSectionColumn(
                              title: 'FOCUS TIMER',
                              accent: _kLedgeOrange,
                              child: FocusWidget(),
                            ),
                          ),
                          const _VerticalHairline(),
                          const SizedBox(
                            width: 245,
                            child: _LedgeSectionColumn(
                              title: 'TASKS',
                              accent: _kLedgeBlue,
                              child: TasksWidget(),
                            ),
                          ),
                          const _VerticalHairline(),
                          SizedBox(
                            width: 225,
                            child: _NotesSectionCard(),
                          ),
                          const _VerticalHairline(),
                          SizedBox(
                            width: 300,
                            child: _StatsSection(snapshot: statsSnapshot),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 22,
                      child: _MusicSection(isPlaying: isPlaying),
                    ),
                    const _VerticalHairline(),
                    const Expanded(
                      flex: 26,
                      child: _LedgeSectionColumn(
                        title: 'FOCUS TIMER',
                        accent: _kLedgeOrange,
                        child: FocusWidget(),
                      ),
                    ),
                    const _VerticalHairline(),
                    const Expanded(
                      flex: 22,
                      child: _LedgeSectionColumn(
                        title: 'TASKS',
                        accent: _kLedgeBlue,
                        child: TasksWidget(),
                      ),
                    ),
                    const _VerticalHairline(),
                    Expanded(
                      flex: 20,
                      child: _NotesSectionCard(),
                    ),
                    const _VerticalHairline(),
                    Expanded(
                      flex: 24,
                      child: _StatsSection(snapshot: statsSnapshot),
                    ),
                  ],
                );
              },
            ),
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, thickness: 1, color: _kLedgeWhite10),
          ),

          // Lower horizontal hairline-divided strip: Local Dev | Orbit AI (prominent wide panel)
          SizedBox(
            height: 300,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 42,
                  child: _LocalDevSection(
                    ports: ports,
                    gitRepos: gitRepos,
                    gitPathCtrl: gitPathCtrl,
                    onAddGitRepo: onAddGitRepo,
                    onRemoveGitRepo: onRemoveGitRepo,
                    onDetectRepos: onDetectRepos,
                    onRefreshPorts: onRefreshPorts,
                    onCopyUrl: onCopyUrl,
                    onOpenUrl: onOpenUrl,
                  ),
                ),
                const _VerticalHairline(),
                const Expanded(
                  flex: 58,
                  child: _LedgeSectionColumn(
                    title: 'ORBIT AI',
                    accent: _kLedgeBlue,
                    child: AiCompanionWidget(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  const _VerticalHairline();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(horizontal: 14),
      color: _kLedgeWhite10,
    );
  }
}

class _LedgeSectionColumn extends StatelessWidget {
  final String title;
  final Color accent;
  final Widget? trailing;
  final Widget child;

  const _LedgeSectionColumn({
    required this.title,
    required this.accent,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: _kLedgeWhite55,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 8),
        Expanded(child: child),
      ],
    );
  }
}

class _MusicSection extends StatelessWidget {
  final bool isPlaying;

  const _MusicSection({required this.isPlaying});

  @override
  Widget build(BuildContext context) {
    return _LedgeSectionColumn(
      title: 'MUSIC',
      accent: isPlaying ? _kLedgeGreen : _kLedgeWhite55,
      trailing: LedgeMusicBars(
        isPlaying: isPlaying,
        color: isPlaying ? _kLedgeGreen : _kLedgeWhite55,
        height: 11,
      ),
      child: const SingleChildScrollView(child: SpotifyWidget()),
    );
  }
}

class _NotesSectionCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _LedgeSectionColumn(
      title: 'NOTES',
      accent: _kLedgeYellow,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _kLedgeWhite08,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const NotesWidget(),
      ),
    );
  }
}

class _StatsSection extends StatelessWidget {
  final LedgeStatsSnapshot snapshot;

  const _StatsSection({required this.snapshot});

  @override
  Widget build(BuildContext context) {
    return _LedgeSectionColumn(
      title: 'STATS',
      accent: _kLedgeGreen,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LedgeStatsView(snapshot: snapshot),
          ],
        ),
      ),
    );
  }
}

class _LocalDevSection extends StatelessWidget {
  final List<LocalPortEntry> ports;
  final List<GitRepoEntry> gitRepos;
  final TextEditingController gitPathCtrl;
  final ValueChanged<String> onAddGitRepo;
  final ValueChanged<String> onRemoveGitRepo;
  final VoidCallback onDetectRepos;
  final VoidCallback onRefreshPorts;
  final ValueChanged<String> onCopyUrl;
  final ValueChanged<String> onOpenUrl;

  const _LocalDevSection({
    required this.ports,
    required this.gitRepos,
    required this.gitPathCtrl,
    required this.onAddGitRepo,
    required this.onRemoveGitRepo,
    required this.onDetectRepos,
    required this.onRefreshPorts,
    required this.onCopyUrl,
    required this.onOpenUrl,
  });

  @override
  Widget build(BuildContext context) {
    return _LedgeSectionColumn(
      title: 'LOCAL DEV',
      accent: _kLedgeBlue,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onDetectRepos,
            borderRadius: BorderRadius.circular(6),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: Text(
                'Detect',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _kLedgeBlue,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh git & ports',
            icon: const Icon(Icons.refresh, size: 13, color: _kLedgeWhite55),
            constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
            padding: EdgeInsets.zero,
            onPressed: () {
              onDetectRepos();
              onRefreshPorts();
            },
          ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: gitPathCtrl,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Repo folder path...',
                      isDense: true,
                      filled: true,
                      fillColor: _kLedgeWhite08,
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(8)),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (v) {
                      onAddGitRepo(v);
                      gitPathCtrl.clear();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GitRepoStatusWidget(
              optedInRepos: gitRepos,
              onRemoveRepo: onRemoveGitRepo,
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, thickness: 1, color: _kLedgeWhite10),
            ),
            LocalhostPortMonitorWidget(
              entries: ports,
              onCopyUrl: onCopyUrl,
              onOpenUrl: onOpenUrl,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Compact Nook Home Tab (560px)
// ---------------------------------------------------------------------------
class _CompactHomeNook extends StatelessWidget {
  final bool isPlaying;
  final LedgeStatsSnapshot statsSnapshot;
  final VoidCallback onOpenStats;
  final VoidCallback onOpenNotes;

  const _CompactHomeNook({
    required this.isPlaying,
    required this.statsSnapshot,
    required this.onOpenStats,
    required this.onOpenNotes,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 160,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              flex: 52,
              child: _MusicSection(isPlaying: isPlaying),
            ),
            const _VerticalHairline(),
            Expanded(
              flex: 48,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: _LedgeSectionColumn(
                      title: 'FOCUS TIMER',
                      accent: _kLedgeOrange,
                      child: FocusWidget(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _QuickNookChip(
                          icon: Icons.speed_outlined,
                          label: statsSnapshot.cpuPercent != null
                              ? 'CPU ${statsSnapshot.cpuPercent!.round()}%'
                              : 'Stats',
                          onTap: onOpenStats,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _QuickNookChip(
                          icon: Icons.note_alt_outlined,
                          label: 'Quick Note',
                          onTap: onOpenNotes,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickNookChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickNookChip({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: _kLedgeWhite08,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13, color: _kLedgeWhite55),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Native Windows Open File Dialog for Tray (`comdlg32.dll` `GetOpenFileNameW`)
// ---------------------------------------------------------------------------
Future<String?> _pickTrayFileNative() async {
  if (!Platform.isWindows) return null;

  final comdlg = DynamicLibrary.open('comdlg32.dll');
  final getOpenFileName = comdlg.lookupFunction<
      Int32 Function(Pointer<_TrayOpenFileNameW>),
      int Function(Pointer<_TrayOpenFileNameW>)>('GetOpenFileNameW');

  const maxChars = 1024;
  const ofnFileMustExist = 0x00001000;
  const ofnPathMustExist = 0x00000800;
  const ofnNoChangeDir = 0x00000008;
  const ofnHideReadOnly = 0x00000004;

  final ofn = calloc<_TrayOpenFileNameW>();
  final fileBuffer = calloc<Uint16>(maxChars);
  final titlePtr = 'Add File to Orbit Tray'.toNativeUtf16();
  final filterUnits = _encodeTrayDoubleNullFilter(const [
    'All Files (*.*)',
    '*.*',
  ]);

  try {
    ofn.ref
      ..lStructSize = sizeOf<_TrayOpenFileNameW>()
      ..hwndOwner = nullptr
      ..hInstance = nullptr
      ..lpstrFilter = filterUnits.cast<Utf16>()
      ..lpstrCustomFilter = nullptr
      ..nMaxCustFilter = 0
      ..nFilterIndex = 1
      ..lpstrFile = fileBuffer.cast<Utf16>()
      ..nMaxFile = maxChars
      ..lpstrFileTitle = nullptr
      ..nMaxFileTitle = 0
      ..lpstrInitialDir = nullptr
      ..lpstrTitle = titlePtr
      ..flags =
          ofnFileMustExist | ofnPathMustExist | ofnNoChangeDir | ofnHideReadOnly
      ..nFileOffset = 0
      ..nFileExtension = 0
      ..lpstrDefExt = nullptr
      ..lCustData = 0
      ..lpfnHook = nullptr
      ..lpTemplateName = nullptr
      ..pvReserved = nullptr
      ..dwReserved = 0
      ..flagsEx = 0;

    final ok = getOpenFileName(ofn);
    if (ok == 0) return null;
    final selected = fileBuffer.cast<Utf16>().toDartString().trim();
    return selected.isEmpty ? null : selected;
  } finally {
    calloc.free(filterUnits);
    calloc.free(titlePtr);
    calloc.free(fileBuffer);
    calloc.free(ofn);
  }
}

Pointer<Uint16> _encodeTrayDoubleNullFilter(List<String> pairs) {
  final units = <int>[];
  for (final s in pairs) {
    units.addAll(s.codeUnits);
    units.add(0);
  }
  units.add(0);
  final ptr = calloc<Uint16>(units.length);
  for (var i = 0; i < units.length; i++) {
    ptr[i] = units[i];
  }
  return ptr;
}

final class _TrayOpenFileNameW extends Struct {
  @Uint32()
  external int lStructSize;
  external Pointer<Void> hwndOwner;
  external Pointer<Void> hInstance;
  external Pointer<Utf16> lpstrFilter;
  external Pointer<Utf16> lpstrCustomFilter;
  @Uint32()
  external int nMaxCustFilter;
  @Uint32()
  external int nFilterIndex;
  external Pointer<Utf16> lpstrFile;
  @Uint32()
  external int nMaxFile;
  external Pointer<Utf16> lpstrFileTitle;
  @Uint32()
  external int nMaxFileTitle;
  external Pointer<Utf16> lpstrInitialDir;
  external Pointer<Utf16> lpstrTitle;
  @Uint32()
  external int flags;
  @Uint16()
  external int nFileOffset;
  @Uint16()
  external int nFileExtension;
  external Pointer<Utf16> lpstrDefExt;
  @IntPtr()
  external int lCustData;
  external Pointer<Void> lpfnHook;
  external Pointer<Utf16> lpTemplateName;
  external Pointer<Void> pvReserved;
  @Uint32()
  external int dwReserved;
  @Uint32()
  external int flagsEx;
}
