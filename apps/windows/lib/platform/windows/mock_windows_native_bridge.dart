import 'dart:ui';
import 'windows_native_bridge.dart';

class MockWindowsNativeBridge implements WindowsNativeBridge {
  OverlayMode currentMode = OverlayMode.indicator;
  bool fullscreenActive = false;
  bool startupEnabled = false;
  Offset cursorPosition = const Offset(960, 100);
  String? clipboardText;
  final List<String> launchedTargets = [];
  final List<MediaControlAction> mediaActions = [];

  @override
  Future<void> initializeOverlay() async {}

  @override
  Future<void> setOverlayMode(OverlayMode mode) async {
    currentMode = mode;
  }

  @override
  Future<bool> isFullscreenForegroundAppActive() async => fullscreenActive;

  @override
  Future<Offset?> getCursorPosition() async => cursorPosition;

  @override
  Future<Rect?> getWindowBounds() async => const Rect.fromLTWH(370, 8, 1180, 720);

  @override
  Future<Rect> getPrimaryMonitorBounds() async => const Rect.fromLTWH(0, 0, 1920, 1080);

  @override
  Future<bool> isStartupEnabled() async => startupEnabled;

  @override
  Future<void> setStartupEnabled(bool enabled) async {
    startupEnabled = enabled;
  }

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
