import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:win32/win32.dart';
import 'package:window_manager/legacy.dart';
import 'windows_native_bridge.dart';

class Win32NativeBridge implements WindowsNativeBridge {
  int _prevIdleTime = 0;
  int _prevKernelTime = 0;
  int _prevUserTime = 0;
  bool _initialized = false;

  static const _runKeyPath = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _appRegName = 'OrbitCompanion';

  @override
  Future<void> initializeOverlay() async {
    if (_initialized) return;
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(160, 22),
      center: false,
      backgroundColor: Color(0x00000000),
      skipTaskbar: true,
      titleBarStyle: TitleBarStyle.hidden,
      alwaysOnTop: true,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.setAsFrameless();
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSkipTaskbar(true);
      await setOverlayMode(OverlayMode.indicator);
    });
    _initialized = true;
  }

  @override
  Future<void> setOverlayMode(OverlayMode mode) async {
    if (mode == OverlayMode.hidden) {
      await windowManager.hide();
      return;
    }

    final monitor = await getPrimaryMonitorBounds();
    if (mode == OverlayMode.indicator) {
      const width = 160.0;
      const height = 22.0;
      final left = monitor.left + (monitor.width - width) / 2;
      await windowManager.setSize(const Size(width, height));
      await windowManager.setPosition(Offset(left, monitor.top));
      await windowManager.setAlwaysOnTop(true);
      await windowManager.show();
    } else {
      final width = (monitor.width - 64).clamp(720.0, 1180.0);
      final height = (monitor.height - 96).clamp(520.0, 720.0);
      final left = monitor.left + (monitor.width - width) / 2;
      await windowManager.setSize(Size(width, height));
      await windowManager.setPosition(Offset(left, monitor.top + 8));
      await windowManager.setAlwaysOnTop(true);
      await windowManager.show();
      await windowManager.focus();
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
      return await windowManager.getBounds();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> isFullscreenForegroundAppActive() async {
    final hwnd = GetForegroundWindow();
    if (hwnd.isNull) return false;

    final pidPtr = calloc<DWORD>();
    final winRect = calloc<RECT>();
    final mi = calloc<MONITORINFO>();
    try {
      GetWindowThreadProcessId(hwnd, pidPtr);
      if (pidPtr.value == GetCurrentProcessId()) {
        return false;
      }

      final style = GetWindowLongPtr(hwnd, GWL_STYLE).value;
      final hasCaption = (style & WS_CAPTION) == WS_CAPTION;

      if (!GetWindowRect(hwnd, winRect).value) return false;
      final hMonitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
      mi.ref.cbSize = sizeOf<MONITORINFO>();
      if (!GetMonitorInfo(hMonitor, mi)) return false;

      final mon = mi.ref.rcMonitor;
      final coversMonitor = winRect.ref.left <= mon.left &&
          winRect.ref.top <= mon.top &&
          winRect.ref.right >= mon.right &&
          winRect.ref.bottom >= mon.bottom;

      return coversMonitor && !hasCaption;
    } finally {
      calloc.free(pidPtr);
      calloc.free(winRect);
      calloc.free(mi);
    }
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
