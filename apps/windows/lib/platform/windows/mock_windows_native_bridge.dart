import 'dart:ui';
import 'windows_native_bridge.dart';

class MockWindowsNativeBridge implements WindowsNativeBridge {
  OverlayMode currentMode = OverlayMode.indicator;
  Rect? windowBounds = const Rect.fromLTWH(770, 4, 380, 52);
  Rect primaryMonitorBounds = const Rect.fromLTWH(0, 0, 1920, 1080);
  Rect primaryMonitorWorkArea = const Rect.fromLTWH(0, 0, 1920, 1032);
  bool isAlwaysOnTop = true;
  bool isVisibleInTaskbar = false;
  final List<OverlayMode> modeHistory = [];
  bool fullscreenActive = false;
  int? foregroundPid;
  int? foregroundHwnd;
  bool startupEnabled = false;
  Offset cursorPosition = const Offset(960, 100);
  String? clipboardText;
  final List<String> launchedTargets = [];
  final List<MediaControlAction> mediaActions = [];

  PowerStatus powerStatus = const PowerStatus(
    isOnAc: true,
    isCharging: false,
    batteryPercent: null,
    isPowerSaver: false,
    isAvailable: true,
  );

  NativeCapabilityStatus snapStatus = NativeCapabilityStatus.available;
  VirtualDesktopState virtualDesktopState = const VirtualDesktopState(
    status: NativeCapabilityStatus.available,
    currentIndex: 0,
    totalCount: 2,
  );
  bool allowVirtualDesktopSwitch = true;

  final Map<String, String> registeredHotkeys = {};
  HotkeyStatus? forcedHotkeyStatus;

  FocusAssistState focusAssistState = const FocusAssistState(
    status: NativeCapabilityStatus.available,
    mode: FocusAssistMode.off,
  );
  DisplayControlState displayControlState = const DisplayControlState(
    status: NativeCapabilityStatus.available,
    brightnessAvailable: true,
    brightnessPercent: 75,
    nightLightAvailable: true,
    nightLightEnabled: false,
  );

  IdleStatus idleStatus = IdleStatus(
    isAvailable: true,
    idleSeconds: 12,
    capturedAt: DateTime.now(),
  );

  MicCaptureState micAvailability = MicCaptureState.idle;
  String? simulatedTranscript = 'draft a prompt to check build warnings';
  bool micCancelled = false;

  List<DetectedIdeStatus> simulatedIdes = const [];
  DateTime? simulatedNow;

  @override
  Future<void> initializeOverlay() async {}

  @override
  Future<void> setOverlayMode(OverlayMode mode) async {
    currentMode = mode;
    modeHistory.add(mode);
    if (mode == OverlayMode.hidden) return;
    if (mode == OverlayMode.fullscreen) {
      isAlwaysOnTop = false;
      isVisibleInTaskbar = true;
      windowBounds = OrbitOverlayWindowSizes.rectForMode(mode, primaryMonitorWorkArea);
    } else {
      isAlwaysOnTop = true;
      isVisibleInTaskbar = false;
      windowBounds = OrbitOverlayWindowSizes.rectForMode(mode, primaryMonitorBounds);
    }
  }

  @override
  Future<bool> isFullscreenForegroundAppActive() async => fullscreenActive;

  @override
  Future<FullscreenCheckResult> checkThirdPartyFullscreen({
    required int selfPid,
    int? selfHwnd,
  }) async {
    final isSelf = (foregroundPid != null && foregroundPid == selfPid) ||
        (selfHwnd != null && foregroundHwnd == selfHwnd);
    if (isSelf) {
      return FullscreenCheckResult(
        isThirdPartyFullscreen: false,
        isSelfWindow: true,
        foregroundPid: foregroundPid,
        foregroundHwnd: foregroundHwnd,
      );
    }
    return FullscreenCheckResult(
      isThirdPartyFullscreen: fullscreenActive,
      isSelfWindow: false,
      foregroundPid: foregroundPid,
      foregroundHwnd: foregroundHwnd,
    );
  }

  @override
  Future<Offset?> getCursorPosition() async => cursorPosition;

  @override
  Future<Rect?> getWindowBounds() async => windowBounds;

  @override
  Future<Rect> getPrimaryMonitorBounds() async => primaryMonitorBounds;

  @override
  Future<Rect> getPrimaryMonitorWorkArea() async => primaryMonitorWorkArea;

  @override
  Future<bool> isStartupEnabled() async => startupEnabled;

  @override
  Future<void> setStartupEnabled(bool enabled) async {
    startupEnabled = enabled;
  }

  @override
  Future<PowerStatus> getPowerStatus() async => powerStatus;

  @override
  Future<SystemMetricsSnapshot> readSystemMetrics() async => SystemMetricsSnapshot(
        cpuPercent: 22.5,
        ramUsedGb: 8.2,
        ramTotalGb: 16.0,
        ramPercent: 51.25,
        gpuAvailable: false,
        gpuTempAvailable: false,
        capturedAt: DateTime.now(),
      );

  @override
  Future<bool> sendMediaAction(MediaControlAction action) async {
    mediaActions.add(action);
    return true;
  }

  @override
  Future<String?> getClipboardText() async => clipboardText;

  @override
  Future<bool> setClipboardText(String text) async {
    clipboardText = text;
    return true;
  }

  @override
  Future<WindowSnapResult> applyWindowSnapPreset(WindowSnapPreset preset) async {
    if (!preset.zone.isValid) {
      return const WindowSnapResult(
        status: NativeCapabilityStatus.error,
        message: 'Invalid window snap zone fractions.',
      );
    }
    if (snapStatus != NativeCapabilityStatus.available) {
      return WindowSnapResult(status: snapStatus);
    }
    final mon = await getPrimaryMonitorBounds();
    return WindowSnapResult(
      status: NativeCapabilityStatus.available,
      appliedBounds: Rect.fromLTWH(
        mon.left + mon.width * preset.zone.xFraction,
        mon.top + mon.height * preset.zone.yFraction,
        mon.width * preset.zone.widthFraction,
        mon.height * preset.zone.heightFraction,
      ),
    );
  }

  @override
  Future<VirtualDesktopState> getVirtualDesktops() async => virtualDesktopState;

  @override
  Future<NativeCapabilityStatus> switchVirtualDesktop(int index) async {
    if (virtualDesktopState.status != NativeCapabilityStatus.available ||
        !allowVirtualDesktopSwitch) {
      return NativeCapabilityStatus.unavailable;
    }
    final total = virtualDesktopState.totalCount ?? 0;
    if (index < 0 || index >= total) {
      return NativeCapabilityStatus.error;
    }
    virtualDesktopState = VirtualDesktopState(
      status: NativeCapabilityStatus.available,
      currentIndex: index,
      totalCount: total,
    );
    return NativeCapabilityStatus.available;
  }

  @override
  Future<HotkeyRegistrationResult> registerGlobalHotkey({
    required String id,
    required String shortcut,
  }) async {
    if (forcedHotkeyStatus != null) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: shortcut,
        status: forcedHotkeyStatus!,
      );
    }
    final trimmed = shortcut.trim();
    if (id.trim().isEmpty || trimmed.isEmpty) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: shortcut,
        status: HotkeyStatus.invalid,
        message: 'Hotkey id and shortcut must be non-empty.',
      );
    }
    if (isReservedOsShortcut(trimmed)) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.reserved,
        message: 'Shortcut is reserved by Windows.',
      );
    }
    final normalized = normalizeShortcutKey(trimmed);
    for (final entry in registeredHotkeys.entries) {
      if (entry.key != id && entry.value == normalized) {
        return HotkeyRegistrationResult(
          id: id,
          shortcut: trimmed,
          status: HotkeyStatus.conflict,
          message: 'Conflicts with "${entry.key}".',
        );
      }
    }
    registeredHotkeys[id] = normalized;
    return HotkeyRegistrationResult(
      id: id,
      shortcut: trimmed,
      status: HotkeyStatus.registered,
    );
  }

  @override
  Future<bool> unregisterGlobalHotkey(String id) async {
    return registeredHotkeys.remove(id) != null;
  }

  @override
  Future<FocusAssistState> getFocusAssist() async => focusAssistState;

  @override
  Future<FocusAssistState> setFocusAssist(FocusAssistMode mode) async {
    if (focusAssistState.status != NativeCapabilityStatus.available) {
      return focusAssistState;
    }
    focusAssistState = FocusAssistState(
      status: NativeCapabilityStatus.available,
      mode: mode,
    );
    return focusAssistState;
  }

  @override
  Future<DisplayControlState> getDisplayControls() async => displayControlState;

  @override
  Future<DisplayControlState> setDisplayBrightness(int percent) async {
    if (percent < 0 || percent > 100) {
      return const DisplayControlState(
        status: NativeCapabilityStatus.error,
        brightnessAvailable: false,
        nightLightAvailable: false,
        message: 'Brightness must be between 0 and 100.',
      );
    }
    if (!displayControlState.brightnessAvailable) {
      return const DisplayControlState.unavailable(
        message: 'Brightness unavailable on this monitor.',
      );
    }
    displayControlState = DisplayControlState(
      status: NativeCapabilityStatus.available,
      brightnessAvailable: true,
      brightnessPercent: percent,
      nightLightAvailable: displayControlState.nightLightAvailable,
      nightLightEnabled: displayControlState.nightLightEnabled,
    );
    return displayControlState;
  }

  @override
  Future<DisplayControlState> setNightLight(bool enabled) async {
    if (!displayControlState.nightLightAvailable) {
      return const DisplayControlState.unavailable(
        message: 'Night Light unavailable on this OS build.',
      );
    }
    displayControlState = DisplayControlState(
      status: NativeCapabilityStatus.available,
      brightnessAvailable: displayControlState.brightnessAvailable,
      brightnessPercent: displayControlState.brightnessPercent,
      nightLightAvailable: true,
      nightLightEnabled: enabled,
    );
    return displayControlState;
  }

  @override
  Future<IdleStatus> getIdleStatus() async => idleStatus;

  @override
  Future<MicCaptureState> checkMicrophoneAvailability() async => micAvailability;

  @override
  Future<VoiceCaptureResult> startVoiceCapture() async {
    micCancelled = false;
    if (micAvailability == MicCaptureState.permissionDenied ||
        micAvailability == MicCaptureState.unavailable ||
        micAvailability == MicCaptureState.error) {
      return VoiceCaptureResult(state: micAvailability);
    }
    return const VoiceCaptureResult(state: MicCaptureState.listening);
  }

  @override
  Future<VoiceCaptureResult> stopVoiceCapture() async {
    if (micAvailability == MicCaptureState.permissionDenied ||
        micAvailability == MicCaptureState.unavailable ||
        micAvailability == MicCaptureState.error) {
      return VoiceCaptureResult(state: micAvailability);
    }
    return VoiceCaptureResult(
      state: MicCaptureState.idle,
      transcript: simulatedTranscript,
      isFinal: true,
    );
  }

  @override
  Future<void> cancelVoiceCapture() async {
    micCancelled = true;
  }

  @override
  Future<List<DetectedIdeStatus>> detectAgenticIdes({
    Duration maxSignalAge = const Duration(seconds: 60),
  }) async {
    final now = simulatedNow ?? DateTime.now();
    return simulatedIdes.map((ide) {
      final resolvedState = DetectedIdeStatus.resolveFreshState(
        ide.state,
        ide.updatedAt,
        maxAge: maxSignalAge,
        now: now,
      );
      final resolvedSwarm = ide.swarmState == null
          ? null
          : DetectedIdeStatus.resolveFreshState(
              ide.swarmState!,
              ide.updatedAt,
              maxAge: maxSignalAge,
              now: now,
            );
      final isStale = ide.updatedAt == null || now.difference(ide.updatedAt!) > maxSignalAge;
      return DetectedIdeStatus(
        source: ide.source,
        isRunning: ide.isRunning,
        state: resolvedState,
        swarmState: resolvedSwarm,
        label: ide.label,
        updatedAt: ide.updatedAt,
        isStale: isStale,
      );
    }).toList();
  }

  @override
  Future<bool> launchTarget({required String type, required String target}) async {
    launchedTargets.add('$type:$target');
    return true;
  }

  @override
  Future<List<String>> searchFilesInApprovedFolder({
    required String folderPath,
    required String query,
    int maxResults = 20,
  }) async =>
      ['$folderPath\\example_$query.txt'];

  @override
  Future<String> captureScreenshot() async => r'C:\Users\Test\Documents\Orbit\Captures\mock.bmp';
}
