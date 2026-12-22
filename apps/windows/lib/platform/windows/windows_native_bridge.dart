import 'dart:ui';

enum OverlayMode { hidden, indicator, dashboard }

enum MediaControlAction { playPause, next, previous, mute }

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

abstract class WindowsNativeBridge {
  Future<void> initializeOverlay();
  Future<void> setOverlayMode(OverlayMode mode);
  Future<bool> isFullscreenForegroundAppActive();
  Future<Offset?> getCursorPosition();
  Future<Rect?> getWindowBounds();
  Future<Rect> getPrimaryMonitorBounds();

  Future<bool> isStartupEnabled();
  Future<void> setStartupEnabled(bool enabled);

  Future<SystemMetricsSnapshot> readSystemMetrics();
  Future<bool> sendMediaAction(MediaControlAction action);
  Future<String?> getClipboardText();
  Future<bool> setClipboardText(String text);

  Future<bool> launchTarget({required String type, required String target});
  Future<List<String>> searchFilesInApprovedFolder({
    required String folderPath,
    required String query,
    int maxResults = 20,
  });
  Future<String> captureScreenshot();
}
