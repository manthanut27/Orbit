import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:win32/win32.dart';
import 'package:window_manager/window_manager.dart';
import 'windows_native_bridge.dart';

class Win32NativeBridge implements WindowsNativeBridge {
  int _prevIdleTime = 0;
  int _prevKernelTime = 0;
  int _prevUserTime = 0;
  bool _initialized = false;
  Window? _window;

  /// Tracks registered shortcuts in-process for collision detection.
  final Map<String, String> _registeredHotkeys = {};

  static const _runKeyPath = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _appRegName = 'OrbitCompanion';

  Window? get _currentWindow => _window ??= WindowManager.instance.getCurrent();

  double _safeDevicePixelRatio() {
    try {
      final view = PlatformDispatcher.instance.implicitView;
      if (view != null && view.devicePixelRatio > 0) {
        return view.devicePixelRatio;
      }
      final views = PlatformDispatcher.instance.views;
      if (views.isNotEmpty && views.first.devicePixelRatio > 0) {
        return views.first.devicePixelRatio;
      }
    } catch (_) {
      // Fallback to 1.0 when running outside a bound Flutter view.
    }
    return 1.0;
  }

  @override
  Future<void> initializeOverlay() async {
    if (_initialized) return;
    final window = _currentWindow;
    if (window != null) {
      window.setSize(OrbitOverlayWindowSizes.collapsedPill.toNative(), false);
      window.backgroundColor = const Color(0x00000000).toNative();
      window.isVisibleInTaskbar = false;
      window.titleBarStyle = TitleBarStyle.hidden;
      window.setFrameless(true);
      window.isAlwaysOnTop = true;
    }
    await setOverlayMode(OverlayMode.indicator);
    _initialized = true;
  }

  @override
  Future<void> setOverlayMode(OverlayMode mode) async {
    final window = _currentWindow;
    if (window == null) return;
    if (mode == OverlayMode.hidden) {
      window.hide();
      return;
    }

    final physicalMonitor = await getPrimaryMonitorBounds();
    final dpr = _safeDevicePixelRatio();
    final logicalMonitor = Rect.fromLTWH(
      physicalMonitor.left / dpr,
      physicalMonitor.top / dpr,
      physicalMonitor.width / dpr,
      physicalMonitor.height / dpr,
    );
    final target = OrbitOverlayWindowSizes.rectForMode(mode, logicalMonitor);
    if (target == null) {
      window.hide();
      return;
    }

    window.setSize(Size(target.width, target.height).toNative(), false);
    window.position = Offset(target.left, target.top).toNative();
    window.isAlwaysOnTop = true;
    window.show();
    if (mode == OverlayMode.dashboard || mode == OverlayMode.fullscreen) {
      window.focus();
    }
  }

  @override
  Future<Rect> getPrimaryMonitorBounds() async {
    final pt = calloc<POINT>();
    final mi = calloc<MONITORINFO>();
    try {
      pt.ref.x = 0;
      pt.ref.y = 0;
      final hMonitor = MonitorFromPoint(pt.ref, MONITOR_DEFAULTTOPRIMARY);
      mi.ref.cbSize = sizeOf<MONITORINFO>();
      if (GetMonitorInfo(hMonitor, mi)) {
        final r = mi.ref.rcMonitor;
        return Rect.fromLTWH(
          r.left.toDouble(),
          r.top.toDouble(),
          (r.right - r.left).toDouble(),
          (r.bottom - r.top).toDouble(),
        );
      }
      return const Rect.fromLTWH(0, 0, 1920, 1080);
    } finally {
      calloc.free(pt);
      calloc.free(mi);
    }
  }

  @override
  Future<Offset?> getCursorPosition() async {
    final pt = calloc<POINT>();
    try {
      if (GetCursorPos(pt).value) {
        return Offset(pt.ref.x.toDouble(), pt.ref.y.toDouble());
      }
      return null;
    } finally {
      calloc.free(pt);
    }
  }

  @override
  Future<Rect?> getWindowBounds() async {
    try {
      return _currentWindow?.bounds.toRect();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<FullscreenCheckResult> checkThirdPartyFullscreen({
    required int selfPid,
    int? selfHwnd,
  }) async {
    final hwnd = GetForegroundWindow();
    if (hwnd.isNull) {
      return const FullscreenCheckResult(
        isThirdPartyFullscreen: false,
        isSelfWindow: false,
      );
    }

    final pidPtr = calloc<DWORD>();
    final winRect = calloc<RECT>();
    final mi = calloc<MONITORINFO>();
    try {
      GetWindowThreadProcessId(hwnd, pidPtr);
      final fgPid = pidPtr.value;
      final fgHwnd = hwnd.address;

      // Never self-hide when Orbit's own window (including Full-Screen Mode) is active.
      final isSelf = fgPid == selfPid || (selfHwnd != null && fgHwnd == selfHwnd);
      if (isSelf) {
        return FullscreenCheckResult(
          isThirdPartyFullscreen: false,
          isSelfWindow: true,
          foregroundPid: fgPid,
          foregroundHwnd: fgHwnd,
        );
      }

      final style = GetWindowLongPtr(hwnd, GWL_STYLE).value;
      final hasCaption = (style & WS_CAPTION) == WS_CAPTION;

      if (!GetWindowRect(hwnd, winRect).value) {
        return const FullscreenCheckResult.unavailable();
      }
      final hMonitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      mi.ref.cbSize = sizeOf<MONITORINFO>();
      if (!GetMonitorInfo(hMonitor, mi)) {
        return const FullscreenCheckResult.unavailable();
      }

      final mon = mi.ref.rcMonitor;
      final coversMonitor = winRect.ref.left <= mon.left &&
          winRect.ref.top <= mon.top &&
          winRect.ref.right >= mon.right &&
          winRect.ref.bottom >= mon.bottom;

      return FullscreenCheckResult(
        isThirdPartyFullscreen: coversMonitor && !hasCaption,
        isSelfWindow: false,
        foregroundPid: fgPid,
        foregroundHwnd: fgHwnd,
      );
    } finally {
      calloc.free(pidPtr);
      calloc.free(winRect);
      calloc.free(mi);
    }
  }

  @override
  Future<bool> isFullscreenForegroundAppActive() async {
    final result = await checkThirdPartyFullscreen(
      selfPid: GetCurrentProcessId(),
    );
    return result.isThirdPartyFullscreen;
  }

  @override
  Future<bool> isStartupEnabled() async {
    final hKeyPtr = calloc<Pointer<NativeType>>();
    final subKey = _runKeyPath.toNativeUtf16().cast<Uint16>();
    final valueName = _appRegName.toNativeUtf16().cast<Uint16>();
    try {
      final status = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        PCWSTR(subKey.cast()),
        0,
        KEY_READ,
        hKeyPtr.cast(),
      );
      if (status != ERROR_SUCCESS) return false;
      final hKey = HKEY(hKeyPtr.value);
      try {
        final query = RegQueryValueEx(
          hKey,
          PCWSTR(valueName.cast()),
          nullptr,
          nullptr,
          nullptr,
        );
        return query == ERROR_SUCCESS;
      } finally {
        RegCloseKey(hKey);
      }
    } finally {
      calloc.free(hKeyPtr);
      calloc.free(subKey);
      calloc.free(valueName);
    }
  }

  @override
  Future<void> setStartupEnabled(bool enabled) async {
    final hKeyPtr = calloc<Pointer<NativeType>>();
    final subKey = _runKeyPath.toNativeUtf16().cast<Uint16>();
    final valueName = _appRegName.toNativeUtf16().cast<Uint16>();
    try {
      final status = RegOpenKeyEx(
        HKEY_CURRENT_USER,
        PCWSTR(subKey.cast()),
        0,
        KEY_WRITE,
        hKeyPtr.cast(),
      );
      if (status != ERROR_SUCCESS) return;
      final hKey = HKEY(hKeyPtr.value);
      try {
        if (enabled) {
          final exePath = '"${Platform.resolvedExecutable}"';
          final exePtr = exePath.toNativeUtf16();
          try {
            final byteLen = (exePath.length + 1) * 2;
            RegSetValueEx(
              hKey,
              PCWSTR(valueName.cast()),
              REG_SZ,
              exePtr.cast<Uint8>(),
              byteLen,
            );
          } finally {
            calloc.free(exePtr);
          }
        } else {
          RegDeleteValue(hKey, PCWSTR(valueName.cast()));
        }
      } finally {
        RegCloseKey(hKey);
      }
    } finally {
      calloc.free(hKeyPtr);
      calloc.free(subKey);
      calloc.free(valueName);
    }
  }

  @override
  Future<PowerStatus> getPowerStatus() async {
    final status = calloc<SYSTEM_POWER_STATUS>();
    try {
      if (!GetSystemPowerStatus(status).value) {
        return const PowerStatus.unavailable();
      }
      final acLine = status.ref.ACLineStatus;
      final batteryFlag = status.ref.BatteryFlag;
      final batteryPct = status.ref.BatteryLifePercent;
      final saverFlag = status.ref.SystemStatusFlag;
      if (acLine == 255) {
        return const PowerStatus.unavailable();
      }
      return PowerStatus(
        isOnAc: acLine == 1,
        isCharging: batteryFlag != 255 && (batteryFlag & 8) == 8,
        batteryPercent: batteryPct == 255 ? null : batteryPct.clamp(0, 100),
        isPowerSaver: saverFlag == 1,
        isAvailable: true,
      );
    } finally {
      calloc.free(status);
    }
  }

  int _fileTimeToInt(FILETIME ft) => (ft.dwHighDateTime << 32) | ft.dwLowDateTime;

  @override
  Future<SystemMetricsSnapshot> readSystemMetrics() async {
    double? cpuPercent;
    double? ramUsedGb;
    double? ramTotalGb;
    double? ramPercent;

    final mem = calloc<MEMORYSTATUSEX>();
    final idle = calloc<FILETIME>();
    final kernel = calloc<FILETIME>();
    final user = calloc<FILETIME>();
    try {
      mem.ref.dwLength = sizeOf<MEMORYSTATUSEX>();
      if (GlobalMemoryStatusEx(mem).value) {
        final totalBytes = mem.ref.ullTotalPhys;
        final availBytes = mem.ref.ullAvailPhys;
        final usedBytes = totalBytes - availBytes;
        ramTotalGb = totalBytes / (1024 * 1024 * 1024);
        ramUsedGb = usedBytes / (1024 * 1024 * 1024);
        ramPercent = mem.ref.dwMemoryLoad.toDouble();
      }

      if (GetSystemTimes(idle, kernel, user).value) {
        final curIdle = _fileTimeToInt(idle.ref);
        final curKernel = _fileTimeToInt(kernel.ref);
        final curUser = _fileTimeToInt(user.ref);

        if (_prevKernelTime != 0) {
          final dIdle = curIdle - _prevIdleTime;
          final dKernel = curKernel - _prevKernelTime;
          final dUser = curUser - _prevUserTime;
          final totalSys = dKernel + dUser;
          if (totalSys > 0) {
            cpuPercent = ((totalSys - dIdle) * 100.0 / totalSys).clamp(0.0, 100.0);
          }
        }
        _prevIdleTime = curIdle;
        _prevKernelTime = curKernel;
        _prevUserTime = curUser;
      }
    } finally {
      calloc.free(mem);
      calloc.free(idle);
      calloc.free(kernel);
      calloc.free(user);
    }

    return SystemMetricsSnapshot(
      cpuPercent: cpuPercent,
      ramUsedGb: ramUsedGb,
      ramTotalGb: ramTotalGb,
      ramPercent: ramPercent,
      gpuAvailable: false,
      gpuTempAvailable: false,
      capturedAt: DateTime.now(),
    );
  }

  @override
  Future<bool> sendMediaAction(MediaControlAction action) async {
    final VIRTUAL_KEY vk;
    switch (action) {
      case MediaControlAction.playPause:
        vk = VK_MEDIA_PLAY_PAUSE;
        break;
      case MediaControlAction.next:
        vk = VK_MEDIA_NEXT_TRACK;
        break;
      case MediaControlAction.previous:
        vk = VK_MEDIA_PREV_TRACK;
        break;
      case MediaControlAction.mute:
        vk = VK_VOLUME_MUTE;
        break;
    }

    final inputs = calloc<INPUT>(2);
    try {
      inputs[0].type = INPUT_KEYBOARD;
      inputs[0].ki.wVk = vk;
      inputs[1].type = INPUT_KEYBOARD;
      inputs[1].ki.wVk = vk;
      inputs[1].ki.dwFlags = KEYEVENTF_KEYUP;
      return SendInput(2, inputs, sizeOf<INPUT>()).value > 0;
    } finally {
      calloc.free(inputs);
    }
  }

  @override
  Future<String?> getClipboardText() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return data?.text;
  }

  @override
  Future<bool> setClipboardText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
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
    final window = _currentWindow;
    if (window == null) {
      return const WindowSnapResult(
        status: NativeCapabilityStatus.unavailable,
        message: 'Active Orbit window handle is unavailable.',
      );
    }
    final monitor = await getPrimaryMonitorBounds();
    final bounds = Rect.fromLTWH(
      monitor.left + monitor.width * preset.zone.xFraction,
      monitor.top + monitor.height * preset.zone.yFraction,
      monitor.width * preset.zone.widthFraction,
      monitor.height * preset.zone.heightFraction,
    );
    try {
      window.setSize(Size(bounds.width, bounds.height).toNative(), false);
      window.position = Offset(bounds.left, bounds.top).toNative();
      return WindowSnapResult(
        status: NativeCapabilityStatus.available,
        appliedBounds: bounds,
      );
    } catch (_) {
      return const WindowSnapResult(
        status: NativeCapabilityStatus.permissionDenied,
        message: 'Unable to reposition window.',
      );
    }
  }

  @override
  Future<VirtualDesktopState> getVirtualDesktops() async {
    // Public Windows APIs do not expose full virtual desktop enumeration/switching
    // safely across builds; undocumented COM interfaces may break on updates.
    return const VirtualDesktopState.unavailable(
      message: 'Virtual desktop API is unavailable on this Windows build.',
    );
  }

  @override
  Future<NativeCapabilityStatus> switchVirtualDesktop(int index) async {
    return NativeCapabilityStatus.unavailable;
  }

  @override
  Future<HotkeyRegistrationResult> registerGlobalHotkey({
    required String id,
    required String shortcut,
  }) async {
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
        message: 'Shortcut is reserved by Windows and cannot be registered.',
      );
    }
    final normalized = normalizeShortcutKey(trimmed);
    for (final entry in _registeredHotkeys.entries) {
      if (entry.key != id && entry.value == normalized) {
        return HotkeyRegistrationResult(
          id: id,
          shortcut: trimmed,
          status: HotkeyStatus.conflict,
          message: 'Shortcut conflicts with existing hotkey "${entry.key}".',
        );
      }
    }
    // OS-level RegisterHotKey hook requires a dedicated native WndProc message pump;
    // return unavailable rather than fabricating active system-wide registration.
    return HotkeyRegistrationResult(
      id: id,
      shortcut: trimmed,
      status: HotkeyStatus.unavailable,
      message: 'Native global hotkey message hook is not yet attached.',
    );
  }

  @override
  Future<bool> unregisterGlobalHotkey(String id) async {
    return _registeredHotkeys.remove(id) != null;
  }

  @override
  Future<FocusAssistState> getFocusAssist() async {
    return const FocusAssistState.unavailable(
      message: 'Focus Assist query API is unavailable on this Windows build.',
    );
  }

  @override
  Future<FocusAssistState> setFocusAssist(FocusAssistMode mode) async {
    return const FocusAssistState.unavailable(
      message: 'Focus Assist control API is unavailable on this Windows build.',
    );
  }

  @override
  Future<DisplayControlState> getDisplayControls() async {
    return const DisplayControlState.unavailable(
      message: 'Display DDC/CI / WMI controls are unavailable.',
    );
  }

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
    return const DisplayControlState.unavailable(
      message: 'Monitor brightness control is unavailable.',
    );
  }

  @override
  Future<DisplayControlState> setNightLight(bool enabled) async {
    return const DisplayControlState.unavailable(
      message: 'Windows Night Light control API is unavailable.',
    );
  }

  @override
  Future<IdleStatus> getIdleStatus() async {
    final info = calloc<LASTINPUTINFO>();
    try {
      info.ref.cbSize = sizeOf<LASTINPUTINFO>();
      if (!GetLastInputInfo(info)) {
        return IdleStatus(isAvailable: false, capturedAt: DateTime.now());
      }
      final tickNow = GetTickCount() & 0xFFFFFFFF;
      final lastInput = info.ref.dwTime & 0xFFFFFFFF;
      final elapsedMs = (tickNow - lastInput) & 0xFFFFFFFF;
      return IdleStatus(
        isAvailable: true,
        idleSeconds: elapsedMs ~/ 1000,
        capturedAt: DateTime.now(),
      );
    } finally {
      calloc.free(info);
    }
  }

  @override
  Future<MicCaptureState> checkMicrophoneAvailability() async {
    // Exact STT engine/provider remains an open decision in spec.md.
    return MicCaptureState.unavailable;
  }

  @override
  Future<VoiceCaptureResult> startVoiceCapture() async {
    return const VoiceCaptureResult(
      state: MicCaptureState.unavailable,
      message: 'Voice STT engine is not yet configured.',
    );
  }

  @override
  Future<VoiceCaptureResult> stopVoiceCapture() async {
    return const VoiceCaptureResult(
      state: MicCaptureState.unavailable,
      message: 'Voice STT engine is not yet configured.',
    );
  }

  @override
  Future<void> cancelVoiceCapture() async {}

  @override
  Future<List<DetectedIdeStatus>> detectAgenticIdes({
    Duration maxSignalAge = const Duration(seconds: 60),
  }) async {
    // Read-only safe placeholder: never inspect IDE credentials, tokens, or source code.
    return const [
      DetectedIdeStatus(
        source: 'antigravity',
        isRunning: false,
        state: AgenticTaskState.unknown,
        swarmState: AgenticTaskState.unknown,
      ),
      DetectedIdeStatus(
        source: 'claude_code',
        isRunning: false,
        state: AgenticTaskState.unknown,
      ),
    ];
  }

  @override
  Future<bool> launchTarget({required String type, required String target}) async {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return false;

    if (type == 'url') {
      final uri = Uri.tryParse(trimmed);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        return false;
      }
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }

    if (trimmed.contains('..')) return false;
    final lower = trimmed.toLowerCase();
    if (lower.endsWith('cmd.exe') ||
        lower.endsWith('powershell.exe') ||
        lower.endsWith('pwsh.exe') ||
        lower.endsWith('wscript.exe') ||
        lower.endsWith('cscript.exe')) {
      return false;
    }

    final normalized = p.normalize(trimmed);
    final exists = (type == 'folder')
        ? Directory(normalized).existsSync()
        : File(normalized).existsSync();
    if (!exists) return false;

    final op = 'open'.toNativeUtf16();
    final file = normalized.toNativeUtf16();
    try {
      final result = ShellExecute(
        null,
        PCWSTR(op.cast()),
        PCWSTR(file.cast()),
        null,
        null,
        SW_SHOWNORMAL,
      );
      return result.address > 32;
    } finally {
      calloc.free(op);
      calloc.free(file);
    }
  }

  @override
  Future<List<String>> searchFilesInApprovedFolder({
    required String folderPath,
    required String query,
    int maxResults = 20,
  }) async {
    final normalized = p.normalize(folderPath.trim());
    if (normalized.contains('..')) return const [];
    final dir = Directory(normalized);
    if (!dir.existsSync()) return const [];

    final q = query.trim().toLowerCase();
    final matches = <String>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (matches.length >= maxResults) break;
      final name = p.basename(entity.path).toLowerCase();
      if (q.isEmpty || name.contains(q)) {
        matches.add(entity.path);
      }
    }
    return matches;
  }

  @override
  Future<String> captureScreenshot() async {
    final docs = await getApplicationDocumentsDirectory();
    final capturesDir = Directory(p.join(docs.path, 'Orbit', 'Captures'));
    if (!capturesDir.existsSync()) {
      capturesDir.createSync(recursive: true);
    }

    final monitor = await getPrimaryMonitorBounds();
    final width = monitor.width.toInt();
    final height = monitor.height.toInt();

    final hdcScreen = GetDC(null);
    final hdcMem = CreateCompatibleDC(hdcScreen);
    final hBitmap = CreateCompatibleBitmap(hdcScreen, width, height);
    final hOld = SelectObject(hdcMem, HGDIOBJ(hBitmap.cast()));

    try {
      BitBlt(
        hdcMem,
        0,
        0,
        width,
        height,
        hdcScreen,
        monitor.left.toInt(),
        monitor.top.toInt(),
        SRCCOPY,
      );

      final bmi = calloc<BITMAPINFO>();
      final rowBytes = ((width * 24 + 31) ~/ 32) * 4;
      final imageSize = rowBytes * height;
      final pixels = calloc<Uint8>(imageSize);

      try {
        bmi.ref.bmiHeader.biSize = sizeOf<BITMAPINFOHEADER>();
        bmi.ref.bmiHeader.biWidth = width;
        bmi.ref.bmiHeader.biHeight = height;
        bmi.ref.bmiHeader.biPlanes = 1;
        bmi.ref.bmiHeader.biBitCount = 24;
        bmi.ref.bmiHeader.biCompression = BI_RGB;

        GetDIBits(hdcMem, hBitmap, 0, height, pixels, bmi, DIB_RGB_COLORS);

        final fileHeader = ByteData(14);
        fileHeader.setUint8(0, 0x42);
        fileHeader.setUint8(1, 0x4D);
        fileHeader.setUint32(2, 54 + imageSize, Endian.little);
        fileHeader.setUint32(10, 54, Endian.little);

        final infoHeader = ByteData(40);
        infoHeader.setUint32(0, 40, Endian.little);
        infoHeader.setInt32(4, width, Endian.little);
        infoHeader.setInt32(8, height, Endian.little);
        infoHeader.setUint16(12, 1, Endian.little);
        infoHeader.setUint16(14, 24, Endian.little);
        infoHeader.setUint32(20, imageSize, Endian.little);

        final fileName = 'orbit_capture_${DateTime.now().millisecondsSinceEpoch}.bmp';
        final outPath = p.join(capturesDir.path, fileName);
        final outFile = File(outPath);
        final bytes = BytesBuilder(copy: false)
          ..add(fileHeader.buffer.asUint8List())
          ..add(infoHeader.buffer.asUint8List())
          ..add(pixels.asTypedList(imageSize));
        await outFile.writeAsBytes(bytes.takeBytes(), flush: true);
        return outPath;
      } finally {
        calloc.free(bmi);
        calloc.free(pixels);
      }
    } finally {
      SelectObject(hdcMem, hOld);
      DeleteObject(HGDIOBJ(hBitmap.cast()));
      DeleteDC(hdcMem);
      ReleaseDC(null, hdcScreen);
    }
  }
}
