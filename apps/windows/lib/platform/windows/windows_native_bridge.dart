import 'dart:ui';

enum OverlayMode { hidden, indicator, strip, dashboard, fullscreen }

/// Centralized default window dimensions and positioning for every Orbit overlay mode.
class OrbitOverlayWindowSizes {
  static const Size collapsedPill = Size(380, 52);
  static const Size expandedStrip = Size(980, 88);

  /// Computes the target window rect within [monitor] for [mode].
  /// Returns `null` for [OverlayMode.hidden].
  static Rect? rectForMode(OverlayMode mode, Rect monitor) {
    switch (mode) {
      case OverlayMode.hidden:
        return null;
      case OverlayMode.indicator:
        final width = collapsedPill.width.clamp(0.0, monitor.width);
        final height = collapsedPill.height.clamp(0.0, monitor.height);
        final left = monitor.left + (monitor.width - width) / 2;
        return Rect.fromLTWH(left, monitor.top + 4, width, height);
      case OverlayMode.strip:
        final maxStripW = (monitor.width - 32).clamp(320.0, expandedStrip.width);
        final width = expandedStrip.width.clamp(0.0, maxStripW);
        final height = expandedStrip.height.clamp(0.0, monitor.height);
        final left = monitor.left + (monitor.width - width) / 2;
        return Rect.fromLTWH(left, monitor.top + 6, width, height);
      case OverlayMode.dashboard:
        final minW = monitor.width < 960.0 ? monitor.width : 960.0;
        final minH = monitor.height < 640.0 ? monitor.height : 640.0;
        final width = (monitor.width - 80).clamp(minW, 1280.0);
        final height = (monitor.height - 96).clamp(minH, 820.0);
        final left = monitor.left + (monitor.width - width) / 2;
        return Rect.fromLTWH(left, monitor.top + 12, width, height);
      case OverlayMode.fullscreen:
        return monitor;
    }
  }
}

enum MediaControlAction { playPause, next, previous, mute }

/// Honest outcome status for Windows native capabilities that may vary by OS build,
/// hardware, drivers, or user permissions.
enum NativeCapabilityStatus {
  available,
  unavailable,
  unsupported,
  permissionDenied,
  error,
}

enum HotkeyStatus {
  registered,
  conflict,
  reserved,
  invalid,
  unavailable,
  error,
}

enum FocusAssistMode { off, priorityOnly, alarmsOnly, unknown }

enum MicCaptureState {
  idle,
  listening,
  transcribing,
  unavailable,
  permissionDenied,
  error,
}

enum AgenticTaskState { working, awaitingApproval, idle, done, error, unknown }

class SystemMetricsSnapshot {
  final double? cpuPercent;
  final double? ramUsedGb;
  final double? ramTotalGb;
  final double? ramPercent;
  final bool gpuAvailable;
  final double? gpuPercent;
  final bool gpuTempAvailable;
  final double? gpuTempCelsius;
  final DateTime capturedAt;

  const SystemMetricsSnapshot({
    this.cpuPercent,
    this.ramUsedGb,
    this.ramTotalGb,
    this.ramPercent,
    this.gpuAvailable = false,
    this.gpuPercent,
    this.gpuTempAvailable = false,
    this.gpuTempCelsius,
    required this.capturedAt,
  });
}

class PowerStatus {
  final bool isOnAc;
  final bool isCharging;
  final int? batteryPercent;
  final bool isPowerSaver;
  final bool isAvailable;

  const PowerStatus({
    required this.isOnAc,
    required this.isCharging,
    this.batteryPercent,
    required this.isPowerSaver,
    required this.isAvailable,
  });

  const PowerStatus.unavailable()
      : isOnAc = false,
        isCharging = false,
        batteryPercent = null,
        isPowerSaver = false,
        isAvailable = false;
}

class FullscreenCheckResult {
  final bool isThirdPartyFullscreen;
  final bool isSelfWindow;
  final int? foregroundPid;
  final int? foregroundHwnd;
  final bool isAvailable;

  const FullscreenCheckResult({
    required this.isThirdPartyFullscreen,
    required this.isSelfWindow,
    this.foregroundPid,
    this.foregroundHwnd,
    this.isAvailable = true,
  });

  const FullscreenCheckResult.unavailable()
      : isThirdPartyFullscreen = false,
        isSelfWindow = false,
        foregroundPid = null,
        foregroundHwnd = null,
        isAvailable = false;
}

class WindowSnapZone {
  final double xFraction;
  final double yFraction;
  final double widthFraction;
  final double heightFraction;

  const WindowSnapZone({
    required this.xFraction,
    required this.yFraction,
    required this.widthFraction,
    required this.heightFraction,
  });

  bool get isValid =>
      xFraction >= 0 &&
      yFraction >= 0 &&
      widthFraction > 0 &&
      heightFraction > 0 &&
      xFraction + widthFraction <= 1.0001 &&
      yFraction + heightFraction <= 1.0001;
}

class WindowSnapPreset {
  final String id;
  final String name;
  final WindowSnapZone zone;

  const WindowSnapPreset({
    required this.id,
    required this.name,
    required this.zone,
  });
}

class WindowSnapResult {
  final NativeCapabilityStatus status;
  final Rect? appliedBounds;
  final String? message;

  const WindowSnapResult({
    required this.status,
    this.appliedBounds,
    this.message,
  });
}

class VirtualDesktopState {
  final NativeCapabilityStatus status;
  final int? currentIndex;
  final int? totalCount;
  final String? message;

  const VirtualDesktopState({
    required this.status,
    this.currentIndex,
    this.totalCount,
    this.message,
  });

  const VirtualDesktopState.unavailable({this.message})
      : status = NativeCapabilityStatus.unavailable,
        currentIndex = null,
        totalCount = null;
}

class HotkeyRegistrationResult {
  final String id;
  final String shortcut;
  final HotkeyStatus status;
  final String? message;

  const HotkeyRegistrationResult({
    required this.id,
    required this.shortcut,
    required this.status,
    this.message,
  });
}

class FocusAssistState {
  final NativeCapabilityStatus status;
  final FocusAssistMode mode;
  final String? message;

  const FocusAssistState({
    required this.status,
    required this.mode,
    this.message,
  });

  const FocusAssistState.unavailable({this.message})
      : status = NativeCapabilityStatus.unavailable,
        mode = FocusAssistMode.unknown;
}

class DisplayControlState {
  final NativeCapabilityStatus status;
  final bool brightnessAvailable;
  final int? brightnessPercent;
  final bool nightLightAvailable;
  final bool? nightLightEnabled;
  final String? message;

  const DisplayControlState({
    required this.status,
    required this.brightnessAvailable,
    this.brightnessPercent,
    required this.nightLightAvailable,
    this.nightLightEnabled,
    this.message,
  });

  const DisplayControlState.unavailable({this.message})
      : status = NativeCapabilityStatus.unavailable,
        brightnessAvailable = false,
        brightnessPercent = null,
        nightLightAvailable = false,
        nightLightEnabled = null;
}

class IdleStatus {
  final bool isAvailable;
  final int? idleSeconds;
  final DateTime capturedAt;

  const IdleStatus({
    required this.isAvailable,
    this.idleSeconds,
    required this.capturedAt,
  });
}

class VoiceCaptureResult {
  final MicCaptureState state;
  final String? transcript;
  final bool isFinal;
  final String? message;

  const VoiceCaptureResult({
    required this.state,
    this.transcript,
    this.isFinal = false,
    this.message,
  });
}

class DetectedIdeStatus {
  final String source;
  final bool isRunning;
  final AgenticTaskState state;
  final AgenticTaskState? swarmState;
  final String? label;
  final DateTime? updatedAt;
  final bool isStale;

  const DetectedIdeStatus({
    required this.source,
    required this.isRunning,
    required this.state,
    this.swarmState,
    this.label,
    this.updatedAt,
    this.isStale = false,
  });

  /// Transitions missing or stale signals to [AgenticTaskState.unknown]
  /// so Orbit never fabricates live IDE or `/swarm` activity.
  static AgenticTaskState resolveFreshState(
    AgenticTaskState state,
    DateTime? updatedAt, {
    Duration maxAge = const Duration(seconds: 60),
    DateTime? now,
  }) {
    if (updatedAt == null) return AgenticTaskState.unknown;
    final current = now ?? DateTime.now();
    if (current.difference(updatedAt) > maxAge) {
      return AgenticTaskState.unknown;
    }
    return state;
  }
}

/// Normalizes a shortcut string (e.g. `" ctrl + alt + del "`) and returns
/// true when it matches a reserved Windows OS shortcut that Orbit must reject.
bool isReservedOsShortcut(String shortcut) {
  final normalized = shortcut
      .toLowerCase()
      .split('+')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (normalized.isEmpty) return false;
  final keySet = normalized.toSet();
  const reservedCombos = <Set<String>>[
    {'ctrl', 'alt', 'delete'},
    {'ctrl', 'alt', 'del'},
    {'win', 'l'},
    {'win', 'd'},
    {'win', 'r'},
    {'win', 'tab'},
    {'alt', 'tab'},
    {'alt', 'f4'},
    {'ctrl', 'shift', 'esc'},
    {'ctrl', 'shift', 'escape'},
  ];
  for (final combo in reservedCombos) {
    if (keySet.length == combo.length && keySet.containsAll(combo)) {
      return true;
    }
  }
  return false;
}

String normalizeShortcutKey(String shortcut) {
  final parts = shortcut
      .toLowerCase()
      .split('+')
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList()
    ..sort();
  return parts.join('+');
}

abstract class WindowsNativeBridge {
  Future<void> initializeOverlay();
  Future<void> setOverlayMode(OverlayMode mode);
  Future<bool> isFullscreenForegroundAppActive();
  Future<FullscreenCheckResult> checkThirdPartyFullscreen({
    required int selfPid,
    int? selfHwnd,
  });
  Future<Offset?> getCursorPosition();
  Future<Rect?> getWindowBounds();
  Future<Rect> getPrimaryMonitorBounds();
  Future<Rect> getPrimaryMonitorWorkArea();

  Future<bool> isStartupEnabled();
  Future<void> setStartupEnabled(bool enabled);

  Future<PowerStatus> getPowerStatus();
  Future<SystemMetricsSnapshot> readSystemMetrics();
  Future<bool> sendMediaAction(MediaControlAction action);
  Future<String?> getClipboardText();
  Future<bool> setClipboardText(String text);

  Future<WindowSnapResult> applyWindowSnapPreset(WindowSnapPreset preset);
  Future<VirtualDesktopState> getVirtualDesktops();
  Future<NativeCapabilityStatus> switchVirtualDesktop(int index);

  Future<HotkeyRegistrationResult> registerGlobalHotkey({
    required String id,
    required String shortcut,
  });
  Future<bool> unregisterGlobalHotkey(String id);

  Future<FocusAssistState> getFocusAssist();
  Future<FocusAssistState> setFocusAssist(FocusAssistMode mode);
  Future<DisplayControlState> getDisplayControls();
  Future<DisplayControlState> setDisplayBrightness(int percent);
  Future<DisplayControlState> setNightLight(bool enabled);

  Future<IdleStatus> getIdleStatus();

  Future<MicCaptureState> checkMicrophoneAvailability();
  Future<VoiceCaptureResult> startVoiceCapture();
  Future<VoiceCaptureResult> stopVoiceCapture();
  Future<void> cancelVoiceCapture();

  Future<List<DetectedIdeStatus>> detectAgenticIdes({
    Duration maxSignalAge = const Duration(seconds: 60),
  });

  Future<bool> launchTarget({required String type, required String target});
  Future<List<String>> searchFilesInApprovedFolder({
    required String folderPath,
    required String query,
    int maxResults = 20,
  });
  Future<String> captureScreenshot();
}
