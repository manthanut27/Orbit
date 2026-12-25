import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/tray_manager.dart' hide Image;
import 'package:win32/win32.dart' show HWND;
import 'package:window_manager/window_manager.dart';
import '../../app/orbit_providers.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/orbit_backdrop.dart';
import '../../core/theme/orbit_glass.dart';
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
import '../settings/settings_dialog.dart';
import '../spotify/spotify_widget.dart';
import '../voice/voice_control_sheet.dart';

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
      if (mode == OverlayMode.hidden || mode == OverlayMode.indicator) {
        final now = DateTime.now();
        if (_cachedMonitor == null ||
            now.difference(_monitorCachedAt) > const Duration(seconds: 5)) {
          _cachedMonitor = await bridge.getPrimaryMonitorBounds();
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
        if (bounds == null) return;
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
      if (text != null) {
        ref.read(clipboardHistoryProvider.notifier).captureIfNew(text);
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
        enableNativePolling: widget.enableNativePolling,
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

const MethodChannel _audioCaptureChannel = MethodChannel('orbit/audio_capture');

Future<void> _openVoiceDialog(
  BuildContext context,
  WidgetRef ref, {
  VoiceDestination initialDestination = VoiceDestination.orbitAction,
}) async {
  VoiceControlUiState initialState = VoiceControlUiState.idle;
  try {
    final res = await _audioCaptureChannel
        .invokeMethod<Map<Object?, Object?>>('checkAvailability');
    final status = res?['status'] as String?;
    initialState = switch (status) {
      'permissionDenied' => VoiceControlUiState.permissionDenied,
      'micUnavailable' => VoiceControlUiState.micUnavailable,
      'error' => VoiceControlUiState.error,
      _ => VoiceControlUiState.idle,
    };
  } on MissingPluginException {
    final micState =
        await ref.read(nativeBridgeProvider).checkMicrophoneAvailability();
    initialState = switch (micState) {
      MicCaptureState.permissionDenied => VoiceControlUiState.permissionDenied,
      MicCaptureState.unavailable => VoiceControlUiState.micUnavailable,
      MicCaptureState.error => VoiceControlUiState.error,
      _ => VoiceControlUiState.idle,
    };
  } on PlatformException {
    initialState = VoiceControlUiState.error;
  }

  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: _VoiceCaptureDialogBody(
          hostContext: context,
          initialState: initialState,
          initialDestination: initialDestination,
        ),
      ),
    ),
  );
}

class _VoiceCaptureDialogBody extends ConsumerStatefulWidget {
  final BuildContext hostContext;
  final VoiceControlUiState initialState;
  final VoiceDestination initialDestination;

  const _VoiceCaptureDialogBody({
    required this.hostContext,
    required this.initialState,
    required this.initialDestination,
  });

  @override
  ConsumerState<_VoiceCaptureDialogBody> createState() =>
      _VoiceCaptureDialogBodyState();
}

class _VoiceCaptureDialogBodyState
    extends ConsumerState<_VoiceCaptureDialogBody> {
  late VoiceControlUiState _state;
  String _transcript = '';
  String? _errorMessage;
  int _sheetNonce = 0;

  @override
  void initState() {
    super.initState();
    _state = widget.initialState;
  }

  @override
  void dispose() {
    if (_state == VoiceControlUiState.listening) {
      _audioCaptureChannel.invokeMethod<void>('cancelCapture').catchError((_) {});
    }
    super.dispose();
  }

  Future<void> _startCapture() async {
    setState(() {
      _state = VoiceControlUiState.listening;
      _errorMessage = null;
    });
    try {
      final res = await _audioCaptureChannel
          .invokeMethod<Map<Object?, Object?>>('startCapture');
      final status = res?['status'] as String?;
      if (!mounted) return;
      if (status == 'permissionDenied') {
        setState(() => _state = VoiceControlUiState.permissionDenied);
      } else if (status == 'micUnavailable') {
        setState(() => _state = VoiceControlUiState.micUnavailable);
      } else if (status != null && status != 'ok') {
        setState(() {
          _state = VoiceControlUiState.error;
          _errorMessage =
              (res?['message'] as String?) ?? 'Could not start recording.';
        });
      }
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _state = VoiceControlUiState.micUnavailable);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceControlUiState.error;
        _errorMessage = e.message ?? 'Microphone capture failed.';
      });
    }
  }

  Future<void> _stopAndTranscribe() async {
    setState(() {
      _state = VoiceControlUiState.transcribing;
      _errorMessage = null;
    });
    try {
      final res = await _audioCaptureChannel
          .invokeMethod<Map<Object?, Object?>>('stopCapture');
      final status = res?['status'] as String?;
      if (!mounted) return;
      if (status == 'permissionDenied') {
        setState(() => _state = VoiceControlUiState.permissionDenied);
        return;
      }
      if (status == 'micUnavailable') {
        setState(() => _state = VoiceControlUiState.micUnavailable);
        return;
      }
      if (status == 'empty') {
        setState(() {
          _state = VoiceControlUiState.error;
          _errorMessage = 'No audio captured. Please try speaking again.';
        });
        return;
      }
      final wavBytes = res?['wavBytes'];
      if (status != 'ok' || wavBytes is! Uint8List || wavBytes.isEmpty) {
        setState(() {
          _state = VoiceControlUiState.error;
          _errorMessage =
              (res?['message'] as String?) ?? 'Audio capture failed.';
        });
        return;
      }

      final apiKey = await ref.read(secureStorageProvider).getGeminiApiKey();
      if (!mounted) return;
      if (apiKey == null || apiKey.trim().isEmpty) {
        setState(() {
          _state = VoiceControlUiState.error;
          _errorMessage =
              'Add your Gemini API key in Settings to transcribe voice.';
        });
        return;
      }

      final text = await _transcribeWavWithGemini(wavBytes, apiKey.trim());
      if (!mounted) return;
      setState(() {
        _transcript = text;
        _state = VoiceControlUiState.review;
        _sheetNonce++;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _state = VoiceControlUiState.error;
        _errorMessage = redactApiKey(e.toString());
      });
    }
  }

  Future<String> _transcribeWavWithGemini(
    Uint8List wavBytes,
    String apiKey,
  ) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/${AppConfig.defaultGeminiModel}:generateContent?key=$apiKey',
    );
    final payload = {
      'contents': [
        {
          'role': 'user',
          'parts': [
            {
              'text':
                  'Transcribe this audio verbatim. Return only the spoken words without extra commentary. Preserve app names, contact names, and quoted messages exactly.',
            },
            {
              'inlineData': {
                'mimeType': 'audio/wav',
                'data': base64Encode(wavBytes),
              },
            },
          ],
        },
      ],
    };
    final res = await http
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) {
      throw Exception(
        redactApiKey(
          'Gemini transcription failed (${res.statusCode}).',
          knownKey: apiKey,
        ),
      );
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) return '';
    final parts = ((candidates.first as Map<String, dynamic>)['content']
            as Map<String, dynamic>?)?['parts'] as List<dynamic>? ??
        const [];
    final buf = StringBuffer();
    for (final raw in parts) {
      if (raw is Map && raw['text'] is String) {
        buf.write(raw['text']);
      }
    }
    return buf.toString().trim();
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        VoiceControlSheet(
          key: ValueKey('voice-sheet-$_sheetNonce-$_state'),
          initialState: _state,
          initialTranscript: _transcript,
          initialDestination: widget.initialDestination,
          errorMessage: _errorMessage,
          onReRecord: _startCapture,
          onDiscard: () {
            if (_state == VoiceControlUiState.listening) {
              _audioCaptureChannel
                  .invokeMethod<void>('cancelCapture')
                  .catchError((_) {});
            }
            Navigator.of(context).pop();
          },
          onConfirmSend: _handleConfirm,
        ),
        const SizedBox(height: OrbitTokens.spaceSm),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (_state == VoiceControlUiState.listening)
              FilledButton.icon(
                onPressed: _stopAndTranscribe,
                icon: const Icon(Icons.stop_circle_outlined, size: 16),
                label: const Text('Stop & Transcribe'),
              )
            else if (_state == VoiceControlUiState.idle ||
                _state == VoiceControlUiState.error ||
                _state == VoiceControlUiState.review)
              FilledButton.tonalIcon(
                onPressed: _startCapture,
                icon: const Icon(Icons.mic_none_outlined, size: 16),
                label: Text(
                  _state == VoiceControlUiState.review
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
// State 01: Collapsed Floating Pill Island (380 × 52)
// ---------------------------------------------------------------------------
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
    final a11y = ref.watch(accessibilityOverridesProvider);

    final cpuLabel = metrics?.cpuPercent != null
        ? 'CPU ${metrics!.cpuPercent!.round()}%'
        : 'CPU --';
    final ramLabel = metrics?.ramPercent != null
        ? 'RAM ${metrics!.ramPercent!.round()}%'
        : 'RAM --';

    final antigravityTone = _ideTone(ides, 'antigravity');
    final claudeTone = _ideTone(ides, 'claude_desktop');

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: MouseRegion(
        onEnter: (_) => onExpandStrip(),
        child: GestureDetector(
          onTap: onExpandStrip,
          onDoubleTap: onOpenDashboard,
          child: Container(
            width: double.infinity,
            height: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: a11y.highContrast
                  ? Colors.black
                  : const Color(0xF50E1218),
              borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
              border: Border.all(
                color: a11y.highContrast
                    ? Colors.white
                    : const Color(0x24FFFFFF),
                width: a11y.highContrast ? 2 : 1,
              ),
            ),
            child: Center(
              child: SizedBox(
                height: 36,
                child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: const BoxDecoration(
                          color: OrbitTokens.accentPrimary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _PillStatChip(text: cpuLabel),
                      const SizedBox(width: 4),
                      _PillStatChip(text: ramLabel),
                      const SizedBox(width: 7),
                      _TinyStatusDot(
                        tone: antigravityTone,
                        tooltip: 'Antigravity: ${antigravityTone.label}',
                      ),
                      const SizedBox(width: 4),
                      _TinyStatusDot(
                        tone: claudeTone,
                        tooltip: 'Claude: ${claudeTone.label}',
                      ),
                      const SizedBox(width: 7),
                      const Text('Ctrl+Space', style: OrbitTokens.typeMicro),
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

class _PillStatChip extends StatelessWidget {
  final String text;

  const _PillStatChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0x0FFFFFFF),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
      ),
      child: Text(
        text,
        style: OrbitTokens.tabularStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// State 02: Expanded Top-Edge Quick-Access Strip (dynamic width × 88)
// ---------------------------------------------------------------------------
/// Computes a compact hover strip width based on the number of active AI apps.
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

void _applyStripRoundRectRgn(Window window, double logicalW, double logicalH, double dpr) {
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

class _ExpandedPillStrip extends ConsumerStatefulWidget {
  final VoidCallback onCollapse;
  final VoidCallback onExpandDashboard;
  final bool enableNativePolling;

  const _ExpandedPillStrip({
    required this.onCollapse,
    required this.onExpandDashboard,
    this.enableNativePolling = true,
  });

  @override
  ConsumerState<_ExpandedPillStrip> createState() => _ExpandedPillStripState();
}

class _ExpandedPillStripState extends ConsumerState<_ExpandedPillStrip> {
  double? _lastAppliedWidth;

  Future<void> _syncStripWindowWidth(int runningAiCount) async {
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
    final maxStripW = (logicalMonitor.width - 32).clamp(320.0, 960.0);
    final targetWidth = computeExpandedStripWidth(runningAiCount, maxWidth: maxStripW);

    if (_lastAppliedWidth != null && (_lastAppliedWidth! - targetWidth).abs() < 1.0) {
      return;
    }

    final window = WindowManager.instance.getCurrent();
    if (window == null) return;

    final height = OrbitOverlayWindowSizes.expandedStrip.height.clamp(0.0, logicalMonitor.height);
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
    final a11y = ref.watch(accessibilityOverridesProvider);
    final overlayMode = ref.watch(overlayModeProvider);

    final cpu = metrics?.cpuPercent != null ? '${metrics!.cpuPercent!.round()}%' : '--';
    final ram = metrics?.ramPercent != null ? '${metrics!.ramPercent!.round()}%' : '--';
    final gpu = (metrics?.gpuAvailable == true && metrics?.gpuPercent != null)
        ? '${metrics!.gpuPercent!.round()}%'
        : 'N/A';

    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final isPlayingNow = spotifyState.currentTrack?.isPlaying ?? smtc.isPlaying;
    final mediaLabel = spotifyState.currentTrack != null
        ? spotifyState.currentTrack!.title
        : (smtc.hasTrack ? smtc.title : 'No active media');

    final runningAi = (ides ?? const <DetectedIdeStatus>[])
        .where((i) => i.isRunning)
        .toList();

    if (widget.enableNativePolling &&
        Platform.isWindows &&
        overlayMode == OverlayMode.strip) {
      final count = runningAi.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncStripWindowWidth(count);
      });
    }

    final mediaAlbum = spotifyState.currentTrack != null
        ? spotifyState.currentTrack!.album
        : smtc.album;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: a11y.highContrast
              ? Colors.black
              : const Color(0xF50E1218),
          borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
          border: Border.all(
            color: a11y.highContrast
                ? Colors.white
                : const Color(0x24FFFFFF),
            width: a11y.highContrast ? 2 : 1,
          ),
        ),
        child: Center(
          child: SizedBox(
            height: 56,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // System stats (CPU, RAM, GPU)
                    _MetricChip(label: 'CPU', value: cpu),
                    const SizedBox(width: 6),
                    _MetricChip(label: 'RAM', value: ram),
                    const SizedBox(width: 6),
                    _MetricChip(label: 'GPU', value: gpu),
                    const _StripDivider(),
                    // Media peek: album cover + song title + album name + Prev/Play/Next
                    OrbitAlbumArt(
                      smtcThumbnail: smtc.thumbnail,
                      spotifyArtUrl: spotifyState.currentTrack?.albumArtUrl,
                      size: 34,
                      borderRadius: 6,
                      iconSize: 16,
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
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
                              color: OrbitTokens.textPrimary,
                            ),
                          ),
                          if (mediaAlbum.isNotEmpty)
                            Text(
                              mediaAlbum,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                color: OrbitTokens.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Previous track',
                      icon: const Icon(Icons.skip_previous, size: 16),
                      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                      padding: EdgeInsets.zero,
                      onPressed: () async {
                        if (spotifyState.isConnected && spotifyState.currentTrack != null) {
                          await ref.read(spotifyProvider.notifier).previousTrack();
                        } else if (!await ref.read(smtcProvider.notifier).previousTrack()) {
                          await ref.read(nativeBridgeProvider).sendMediaAction(MediaControlAction.previous);
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'Play / Pause media',
                      icon: Icon(
                        isPlayingNow ? Icons.pause : Icons.play_arrow,
                        size: 18,
                      ),
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: EdgeInsets.zero,
                      onPressed: () async {
                        if (spotifyState.isConnected && spotifyState.currentTrack != null) {
                          await ref.read(spotifyProvider.notifier).togglePlayPause();
                        } else if (!await ref.read(smtcProvider.notifier).togglePlayPause()) {
                          await ref.read(nativeBridgeProvider).sendMediaAction(MediaControlAction.playPause);
                        }
                      },
                    ),
                    IconButton(
                      tooltip: 'Next track',
                      icon: const Icon(Icons.skip_next, size: 16),
                      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                      padding: EdgeInsets.zero,
                      onPressed: () async {
                        if (spotifyState.isConnected && spotifyState.currentTrack != null) {
                          await ref.read(spotifyProvider.notifier).nextTrack();
                        } else if (!await ref.read(smtcProvider.notifier).nextTrack()) {
                          await ref.read(nativeBridgeProvider).sendMediaAction(MediaControlAction.next);
                        }
                      },
                    ),
                    // Show ONLY currently running AI apps on the hover strip
                    if (runningAi.isNotEmpty) ...[
                      const _StripDivider(),
                      for (final ide in runningAi) ...[
                        _StripStatusPill(
                          label: switch (ide.source) {
                            'antigravity' => 'Antigravity',
                            'claude_desktop' => 'Claude',
                            'chatgpt_desktop' => 'ChatGPT',
                            _ => ide.source,
                          },
                          tone: _ideTone(ides, ide.source),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                    const _StripDivider(),
                    FilledButton.tonalIcon(
                      onPressed: widget.onExpandDashboard,
                      icon: const Icon(Icons.open_in_full, size: 13),
                      label: const Text('Dashboard', style: TextStyle(fontSize: 11)),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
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

class _StripDivider extends StatelessWidget {
  const _StripDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: OrbitTokens.borderHairline,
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
        color: OrbitTokens.bgElevated.withValues(alpha: 0.72),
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

class _TopBarSyncButton extends ConsumerWidget {
  const _TopBarSyncButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncProvider);
    return TextButton.icon(
      onPressed: sync.syncing
          ? null
          : () => ref.read(syncProvider.notifier).syncNow(),
      icon: sync.syncing
          ? const SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.sync, size: 15),
      label: Text(
        sync.pendingCount > 0 ? 'Sync (${sync.pendingCount})' : 'Synced',
        style: const TextStyle(fontSize: 11),
      ),
    );
  }
}

class _IslandMetricsText extends ConsumerWidget {
  const _IslandMetricsText();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metrics = ref.watch(systemMetricsProvider).value;
    final cpu = metrics?.cpuPercent != null ? '${metrics!.cpuPercent!.round()}%' : '--';
    final ram = metrics?.ramPercent != null ? '${metrics!.ramPercent!.round()}%' : '--';
    final gpu = (metrics?.gpuAvailable == true && metrics?.gpuPercent != null)
        ? '${metrics!.gpuPercent!.round()}%'
        : 'N/A';

    return Text(
      'Orbit   CPU $cpu · RAM $ram · GPU $gpu',
      style: OrbitTokens.tabularStyle(fontSize: 11),
    );
  }
}

class _IslandMediaSection extends ConsumerWidget {
  const _IslandMediaSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spotifyState = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final islandMediaLabel = spotifyState.currentTrack != null
        ? spotifyState.currentTrack!.title
        : (smtc.hasTrack ? smtc.title : 'No active media');

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OrbitAlbumArt(
          smtcThumbnail: smtc.thumbnail,
          spotifyArtUrl: spotifyState.currentTrack?.albumArtUrl,
          size: 24,
          borderRadius: 5,
          iconSize: 13,
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Text(
            islandMediaLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: OrbitTokens.textPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _IslandAgenticStatus extends ConsumerWidget {
  const _IslandAgenticStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ides = ref.watch(detectedIdesProvider).value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StripStatusPill(
          label: 'Antigravity',
          tone: _ideTone(ides, 'antigravity'),
        ),
        const SizedBox(width: 6),
        _StripStatusPill(
          label: 'Claude',
          tone: _ideTone(ides, 'claude_desktop'),
        ),
        const SizedBox(width: 6),
        _StripStatusPill(
          label: 'ChatGPT',
          tone: _ideTone(ides, 'chatgpt_desktop'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Screen 01: Customizable Dashboard Overlay (Stitch Dark Obsidian Glass)
// ---------------------------------------------------------------------------
class _DashboardWorkspace extends ConsumerWidget {
  final bool animateBackdrop;

  const _DashboardWorkspace({required this.animateBackdrop});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layouts = ref.watch(layoutsProvider);
    final activeId = ref.watch(activeLayoutIdProvider);
    final layoutMode = ref.watch(layoutModeProvider);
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

    final powerBadgeLabel = switch (power) {
      null => 'Power ?',
      PowerStatus(isAvailable: false) => 'Power ?',
      PowerStatus(isOnAc: true) => 'Live Wallpaper: Active (AC)',
      _ when lowBattery => 'Low Battery · Paused',
      _ => 'Battery · Paused',
    };

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ClipRRect(
        borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: highContrast ? Colors.black : OrbitTokens.bgCanvas,
            borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
            border: Border.all(
              color: highContrast ? Colors.white : OrbitTokens.borderHairline,
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: OrbitBackdrop(
                  animate: animateBackdrop,
                  onBattery: onBattery,
                  reducedMotion: reducedMotion,
                  intensity: highContrast ? 0.0 : 0.45,
                ),
              ),
              Column(
                children: [
                  // Top command bar
                  OrbitGlassSurface(
                    borderRadius: 0,
                    fillColor: highContrast
                        ? Colors.black
                        : OrbitTokens.bgElevated.withValues(alpha: onBattery ? 0.96 : 0.78),
                    borderColor: highContrast ? Colors.white : OrbitTokens.borderHairline,
                    onBattery: onBattery,
                    lowBattery: lowBattery,
                    highContrast: highContrast,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (id) {
                              if (id != null) {
                                ref.read(activeLayoutIdProvider.notifier).select(id);
                              }
                            },
                          ),
                          TextButton.icon(
                            onPressed: () => ref.read(editGridProvider.notifier).toggle(),
                            icon: Icon(
                              editGrid ? Icons.grid_on : Icons.grid_off_outlined,
                              size: 15,
                            ),
                            label: Text(
                              editGrid ? 'Grid On' : 'Edit Grid',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          const _TopBarSyncButton(),
                          const SizedBox(width: 8),
                          _StripStatusPill(
                            label: powerBadgeLabel,
                            tone: onBattery
                                ? OrbitStatusTone.paused
                                : (power?.isAvailable == true
                                    ? OrbitStatusTone.done
                                    : OrbitStatusTone.unknown),
                          ),
                          const SizedBox(width: 8),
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
                          const SizedBox(width: 6),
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
                            icon: const Icon(Icons.keyboard_arrow_up, size: 18),
                            onPressed: () => ref
                                .read(orbitShellModeProvider.notifier)
                                .setMode(OrbitShellMode.collapsedPill),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Embedded Dynamic Island summary strip (non-blurred for smooth scroll perf)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: RepaintBoundary(
                      child: OrbitGlassSurface(
                        borderRadius: OrbitTokens.radiusPill,
                        useBlur: false,
                        fillColor: const Color(0xEB10141C),
                        onBattery: onBattery,
                        lowBattery: lowBattery,
                        highContrast: highContrast,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  color: OrbitTokens.accentPrimary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const _IslandMetricsText(),
                              const _StripDivider(),
                              const _IslandMediaSection(),
                              const _StripDivider(),
                              InkWell(
                                borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
                                onTap: () => _openVoiceDialog(context, ref),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  child: Icon(Icons.mic_none, size: 14, color: OrbitTokens.textSecondary),
                                ),
                              ),
                              const _StripDivider(),
                              const _IslandAgenticStatus(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Main content: SAME Stitch Bento grid with in-place Edit Grid controls
                  Expanded(
                    child: _StitchBentoGrid(
                      isEditing: editGrid,
                      onDoneEditing: () => ref.read(editGridProvider.notifier).toggle(),
                      onBattery: onBattery,
                      lowBattery: lowBattery,
                      highContrast: highContrast,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BentoItemSpec {
  final String id;
  final String title;
  final IconData icon;
  final double height;
  final Widget child;

  const _BentoItemSpec({
    required this.id,
    required this.title,
    required this.icon,
    required this.height,
    required this.child,
  });
}

class _StitchBentoGrid extends ConsumerStatefulWidget {
  final bool isEditing;
  final VoidCallback onDoneEditing;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;

  const _StitchBentoGrid({
    required this.isEditing,
    required this.onDoneEditing,
    required this.onBattery,
    required this.lowBattery,
    required this.highContrast,
  });

  @override
  ConsumerState<_StitchBentoGrid> createState() => _StitchBentoGridState();
}

class _StitchBentoGridState extends ConsumerState<_StitchBentoGrid> {
  static const List<String> _defaultOrder = [
    'focus',
    'system',
    'tasks',
    'notes',
    'spotify',
    'ai',
    'git',
    'ports',
  ];

  List<String> _order = List<String>.from(_defaultOrder);
  final Set<String> _hidden = <String>{};
  List<LocalPortEntry> _ports = const [];
  List<GitRepoEntry> _gitRepos = const [];
  final _gitPathCtrl = TextEditingController();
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
  }

  @override
  void dispose() {
    _portsTimer?.cancel();
    _gitTimer?.cancel();
    _gitPathCtrl.dispose();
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

  void _moveCard(String id, int delta) {
    final idx = _order.indexOf(id);
    final next = idx + delta;
    if (idx < 0 || next < 0 || next >= _order.length) return;
    setState(() {
      final item = _order.removeAt(idx);
      _order.insert(next, item);
    });
  }

  void _resetLayout() {
    setState(() {
      _order = List<String>.from(_defaultOrder);
      _hidden.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final specs = <String, _BentoItemSpec>{
      'focus': const _BentoItemSpec(
        id: 'focus',
        title: 'FOCUS TIMER',
        icon: Icons.timer_outlined,
        height: 255,
        child: FocusWidget(),
      ),
      'system': const _BentoItemSpec(
        id: 'system',
        title: 'SYSTEM TELEMETRY',
        icon: Icons.monitor_heart_outlined,
        height: 255,
        child: SystemMediaWidget(),
      ),
      'tasks': const _BentoItemSpec(
        id: 'tasks',
        title: 'TASKS',
        icon: Icons.check_circle_outline,
        height: 290,
        child: TasksWidget(),
      ),
      'notes': const _BentoItemSpec(
        id: 'notes',
        title: 'NOTES',
        icon: Icons.note_alt_outlined,
        height: 290,
        child: NotesWidget(),
      ),
      'spotify': const _BentoItemSpec(
        id: 'spotify',
        title: 'SPOTIFY',
        icon: Icons.album_outlined,
        height: 290,
        child: SingleChildScrollView(child: SpotifyWidget()),
      ),
      'git': _BentoItemSpec(
        id: 'git',
        title: 'LOCAL GIT REPO',
        icon: Icons.source_outlined,
        height: 245,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _gitPathCtrl,
                    style: const TextStyle(fontSize: 11),
                    decoration: const InputDecoration(
                      hintText: 'Repo folder path...',
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      _addGitRepo(v);
                      _gitPathCtrl.clear();
                    },
                  ),
                ),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _detectEditorRepos,
                  child: const Text('Detect', style: TextStyle(fontSize: 11)),
                ),
                IconButton(
                  tooltip: 'Refresh git repositories',
                  icon: const Icon(Icons.refresh, size: 15),
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  padding: EdgeInsets.zero,
                  onPressed: _detectEditorRepos,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: GitRepoStatusWidget(
                  optedInRepos: _gitRepos,
                  onRemoveRepo: _removeGitRepo,
                ),
              ),
            ),
          ],
        ),
      ),
      'ports': _BentoItemSpec(
        id: 'ports',
        title: 'LOCALHOST PORTS',
        icon: Icons.lan_outlined,
        height: 245,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${_ports.length} active port(s)',
                  style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Refresh localhost ports',
                  icon: const Icon(Icons.refresh, size: 15),
                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                  padding: EdgeInsets.zero,
                  onPressed: _refreshPorts,
                ),
              ],
            ),
            Expanded(
              child: SingleChildScrollView(
                child: LocalhostPortMonitorWidget(
                  entries: _ports,
                  onCopyUrl: (url) => Clipboard.setData(ClipboardData(text: url)),
                  onOpenUrl: (url) => ref
                      .read(nativeBridgeProvider)
                      .launchTarget(type: 'url', target: url),
                ),
              ),
            ),
          ],
        ),
      ),
      'ai': const _BentoItemSpec(
        id: 'ai',
        title: 'ORBIT AI',
        icon: Icons.auto_awesome,
        height: 390,
        child: AiCompanionWidget(),
      ),
    };

    final visibleIds = _order.where((id) => !_hidden.contains(id)).toList();
    final hiddenIds = _order.where((id) => _hidden.contains(id)).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth - (OrbitTokens.spaceLg * 2);
        const gap = 16.0;
        final cols = totalWidth >= 1000 ? 3 : (totalWidth >= 660 ? 2 : 1);
        final cardWidth = (totalWidth - (gap * (cols - 1))) / cols;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(OrbitTokens.spaceLg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.isEditing) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: OrbitTokens.accentSubtle,
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                    border: Border.all(
                      color: OrbitTokens.accentPrimary.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.grid_on, size: 15, color: OrbitTokens.accentBright),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Editing this dashboard in place — reorder or hide cards below.',
                          style: TextStyle(fontSize: 12, color: OrbitTokens.textPrimary),
                        ),
                      ),
                      TextButton(
                        onPressed: _resetLayout,
                        child: const Text('Reset All'),
                      ),
                      const SizedBox(width: 6),
                      FilledButton(
                        onPressed: widget.onDoneEditing,
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ),
                if (hiddenIds.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final id in hiddenIds)
                        ActionChip(
                          avatar: const Icon(Icons.visibility, size: 14),
                          label: Text('Show ${specs[id]!.title}'),
                          onPressed: () => setState(() => _hidden.remove(id)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ],
              Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final id in visibleIds)
                    SizedBox(
                      key: ValueKey('bento-card-$id'),
                      width: id == 'ai' && cols >= 2
                          ? (cardWidth * 2) + gap
                          : cardWidth,
                      child: _BentoCard(
                        title: specs[id]!.title,
                        icon: specs[id]!.icon,
                        height: specs[id]!.height,
                        isEditing: widget.isEditing,
                        onMoveLeft: () => _moveCard(id, -1),
                        onMoveRight: () => _moveCard(id, 1),
                        onHide: () => setState(() => _hidden.add(id)),
                        onBattery: widget.onBattery,
                        lowBattery: widget.lowBattery,
                        highContrast: widget.highContrast,
                        child: specs[id]!.child,
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BentoCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final double height;
  final Widget child;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;
  final bool isEditing;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;
  final VoidCallback? onHide;

  const _BentoCard({
    required this.title,
    required this.icon,
    required this.height,
    required this.child,
    required this.onBattery,
    required this.lowBattery,
    required this.highContrast,
    this.isEditing = false,
    this.onMoveLeft,
    this.onMoveRight,
    this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: RepaintBoundary(
        child: OrbitGlassSurface(
          borderRadius: OrbitTokens.radiusMd,
          useBlur: false,
          fillColor: const Color(0xEB12161E),
          borderColor: isEditing ? OrbitTokens.accentPrimary : const Color(0x1FFFFFFF),
          borderWidth: isEditing ? 1.5 : 1.0,
          onBattery: onBattery,
          lowBattery: lowBattery,
          highContrast: highContrast,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: OrbitTokens.accentSubtle,
                      borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
                      border: Border.all(
                        color: OrbitTokens.accentPrimary.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(icon, size: 13, color: OrbitTokens.accentBright),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.75,
                        color: OrbitTokens.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isEditing) ...[
                    IconButton(
                      tooltip: 'Move earlier',
                      icon: const Icon(Icons.arrow_back, size: 14),
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      padding: EdgeInsets.zero,
                      onPressed: onMoveLeft,
                    ),
                    IconButton(
                      tooltip: 'Move later',
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      padding: EdgeInsets.zero,
                      onPressed: onMoveRight,
                    ),
                    IconButton(
                      tooltip: 'Hide card',
                      icon: const Icon(Icons.visibility_off_outlined, size: 14),
                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                      padding: EdgeInsets.zero,
                      onPressed: onHide,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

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
        AgenticTaskState.done => OrbitStatusTone.done,
        AgenticTaskState.idle => OrbitStatusTone.idle,
        AgenticTaskState.error => OrbitStatusTone.error,
        AgenticTaskState.unknown => OrbitStatusTone.unknown,
      };
    }
  }
  return OrbitStatusTone.unknown;
}
