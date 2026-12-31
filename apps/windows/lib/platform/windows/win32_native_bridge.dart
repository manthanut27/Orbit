import 'dart:convert';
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

// PDH (Performance Data Helper) FFI bindings for Windows 10/11 Task Manager
// accurate CPU (% Processor Utility) and GPU (% 3D Engine Utilization) telemetry.
const int _pdhFmtDouble = 0x00000200;
const int _pdhFmtNoCap100 = 0x00008000;
const int _pdhMoreData = 0x800007D2; // (uint32) -2147481646
const int _pdhCStatusValidData = 0x00000000;
const int _pdhCStatusNewData = 0x00000001;

final class _PdhFmtCounterValueDouble extends Struct {
  @Uint32()
  external int cStatus;

  @Int32()
  external int padding;

  @Double()
  external double doubleValue;
}

final class _PdhFmtCounterValueItemDouble extends Struct {
  external Pointer<Utf16> szName;

  external _PdhFmtCounterValueDouble fmtValue;
}

typedef _PdhOpenQueryWNative = Uint32 Function(
  Pointer<Utf16> szDataSource,
  IntPtr dwUserData,
  Pointer<IntPtr> phQuery,
);
typedef _PdhOpenQueryWDart = int Function(
  Pointer<Utf16> szDataSource,
  int dwUserData,
  Pointer<IntPtr> phQuery,
);

typedef _PdhAddEnglishCounterWNative = Uint32 Function(
  IntPtr hQuery,
  Pointer<Utf16> szFullCounterPath,
  IntPtr dwUserData,
  Pointer<IntPtr> phCounter,
);
typedef _PdhAddEnglishCounterWDart = int Function(
  int hQuery,
  Pointer<Utf16> szFullCounterPath,
  int dwUserData,
  Pointer<IntPtr> phCounter,
);

typedef _PdhCollectQueryDataNative = Uint32 Function(IntPtr hQuery);
typedef _PdhCollectQueryDataDart = int Function(int hQuery);

typedef _PdhGetFormattedCounterValueNative = Uint32 Function(
  IntPtr hCounter,
  Uint32 dwFormat,
  Pointer<Uint32> lpdwType,
  Pointer<_PdhFmtCounterValueDouble> pValue,
);
typedef _PdhGetFormattedCounterValueDart = int Function(
  int hCounter,
  int dwFormat,
  Pointer<Uint32> lpdwType,
  Pointer<_PdhFmtCounterValueDouble> pValue,
);

typedef _PdhGetFormattedCounterArrayWNative = Uint32 Function(
  IntPtr hCounter,
  Uint32 dwFormat,
  Pointer<Uint32> lpdwBufferSize,
  Pointer<Uint32> lpdwItemCount,
  Pointer<Void> itemBuffer,
);
typedef _PdhGetFormattedCounterArrayWDart = int Function(
  int hCounter,
  int dwFormat,
  Pointer<Uint32> lpdwBufferSize,
  Pointer<Uint32> lpdwItemCount,
  Pointer<Void> itemBuffer,
);

// Read-only Win32 Toolhelp32 process snapshot helper for detecting
// Antigravity IDE, Claude Desktop, and ChatGPT Desktop without shell commands.
const int _th32csSnapProcess = 0x00000002;
const int _maxPath = 260;

final class _ProcessEntry32W extends Struct {
  @Uint32()
  external int dwSize;
  @Uint32()
  external int cntUsage;
  @Uint32()
  external int th32ProcessID;
  @IntPtr()
  external int th32DefaultHeapID;
  @Uint32()
  external int th32ModuleID;
  @Uint32()
  external int cntThreads;
  @Uint32()
  external int th32ParentProcessID;
  @Int32()
  external int pcPriClassBase;
  @Uint32()
  external int dwFlags;
  @Array(_maxPath)
  external Array<Uint16> szExeFile;
}

typedef _CreateToolhelp32SnapshotNative = IntPtr Function(
  Uint32 dwFlags,
  Uint32 th32ProcessID,
);
typedef _CreateToolhelp32SnapshotDart = int Function(
  int dwFlags,
  int th32ProcessID,
);
typedef _Process32FirstWNative = Int32 Function(
  IntPtr hSnapshot,
  Pointer<_ProcessEntry32W> lppe,
);
typedef _Process32FirstWDart = int Function(
  int hSnapshot,
  Pointer<_ProcessEntry32W> lppe,
);
typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

Set<String> _listRunningProcessNames() {
  final names = <String>{};
  try {
    final k32 = DynamicLibrary.open('kernel32.dll');
    final createSnap = k32.lookupFunction<_CreateToolhelp32SnapshotNative,
        _CreateToolhelp32SnapshotDart>('CreateToolhelp32Snapshot');
    final firstW = k32.lookupFunction<_Process32FirstWNative,
        _Process32FirstWDart>('Process32FirstW');
    final nextW = k32.lookupFunction<_Process32FirstWNative,
        _Process32FirstWDart>('Process32NextW');
    final closeHandle = k32
        .lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');

    final snap = createSnap(_th32csSnapProcess, 0);
    if (snap == -1 || snap == 0) return names;

    final entry = calloc<_ProcessEntry32W>();
    try {
      entry.ref.dwSize = sizeOf<_ProcessEntry32W>();
      if (firstW(snap, entry) != 0) {
        do {
          final buf = StringBuffer();
          for (var i = 0; i < _maxPath; i++) {
            final code = entry.ref.szExeFile[i];
            if (code == 0) break;
            buf.writeCharCode(code);
          }
          if (buf.isNotEmpty) {
            names.add(buf.toString().toLowerCase());
          }
        } while (nextW(snap, entry) != 0);
      }
    } finally {
      calloc.free(entry);
      closeHandle(snap);
    }
  } catch (_) {
    // Best-effort read-only process detection; never throw into UI.
  }
  return names;
}

class _PdhTelemetryReader {
  DynamicLibrary? _lib;
  _PdhOpenQueryWDart? _openQuery;
  _PdhAddEnglishCounterWDart? _addCounter;
  _PdhCollectQueryDataDart? _collect;
  _PdhGetFormattedCounterValueDart? _getValue;
  _PdhGetFormattedCounterArrayWDart? _getArray;

  int _queryHandle = 0;
  int _cpuCounter = 0;
  int _gpuCounter = 0;
  bool _initialized = false;
  bool _unavailable = false;

  void _ensureInitialized() {
    if (_initialized || _unavailable) return;
    try {
      final lib = DynamicLibrary.open('pdh.dll');
      _lib = lib;
      _openQuery = lib.lookupFunction<_PdhOpenQueryWNative, _PdhOpenQueryWDart>('PdhOpenQueryW');
      _addCounter = lib.lookupFunction<_PdhAddEnglishCounterWNative, _PdhAddEnglishCounterWDart>(
        'PdhAddEnglishCounterW',
      );
      _collect = lib.lookupFunction<_PdhCollectQueryDataNative, _PdhCollectQueryDataDart>(
        'PdhCollectQueryData',
      );
      _getValue = lib.lookupFunction<_PdhGetFormattedCounterValueNative, _PdhGetFormattedCounterValueDart>(
        'PdhGetFormattedCounterValue',
      );
      _getArray = lib.lookupFunction<_PdhGetFormattedCounterArrayWNative, _PdhGetFormattedCounterArrayWDart>(
        'PdhGetFormattedCounterArrayW',
      );

      final qPtr = calloc<IntPtr>();
      try {
        final openStatus = _openQuery!(nullptr, 0, qPtr);
        if (openStatus != 0) {
          _unavailable = true;
          return;
        }
        _queryHandle = qPtr.value;
      } finally {
        calloc.free(qPtr);
      }

      // Task Manager CPU % metric: % Processor Utility
      final cpuPath = r'\Processor Information(_Total)\% Processor Utility'.toNativeUtf16();
      final cpuPtr = calloc<IntPtr>();
      try {
        if (_addCounter!(_queryHandle, cpuPath, 0, cpuPtr) == 0) {
          _cpuCounter = cpuPtr.value;
        }
      } finally {
        calloc.free(cpuPath);
        calloc.free(cpuPtr);
      }

      // Task Manager GPU % metric: summed 3D engine utilization
      final gpuPath = r'\GPU Engine(*engtype_3D)\Utilization Percentage'.toNativeUtf16();
      final gpuPtr = calloc<IntPtr>();
      try {
        if (_addCounter!(_queryHandle, gpuPath, 0, gpuPtr) == 0) {
          _gpuCounter = gpuPtr.value;
        }
      } finally {
        calloc.free(gpuPath);
        calloc.free(gpuPtr);
      }

      // Prime initial baseline sample so subsequent reads have a valid delta.
      _collect!(_queryHandle);
      _initialized = true;
    } catch (_) {
      _unavailable = true;
    }
  }

  /// Collects one PDH snapshot and returns `(cpuPercent, gpuPercent)`.
  /// Missing or unsupported counters return `null` rather than fabricated values.
  ({double? cpuPercent, double? gpuPercent}) sample() {
    _ensureInitialized();
    if (!_initialized || _unavailable || _queryHandle == 0 || _lib == null) {
      return (cpuPercent: null, gpuPercent: null);
    }

    try {
      if (_collect!(_queryHandle) != 0) {
        return (cpuPercent: null, gpuPercent: null);
      }

      double? cpuPercent;
      if (_cpuCounter != 0) {
        final valPtr = calloc<_PdhFmtCounterValueDouble>();
        try {
          final status = _getValue!(
            _cpuCounter,
            _pdhFmtDouble | _pdhFmtNoCap100,
            nullptr,
            valPtr,
          );
          final cStatus = valPtr.ref.cStatus;
          if (status == 0 && (cStatus == _pdhCStatusValidData || cStatus == _pdhCStatusNewData)) {
            final raw = valPtr.ref.doubleValue;
            if (raw.isFinite) {
              cpuPercent = raw.clamp(0.0, 100.0);
            }
          }
        } finally {
          calloc.free(valPtr);
        }
      }

      double? gpuPercent;
      if (_gpuCounter != 0) {
        final sizePtr = calloc<Uint32>();
        final countPtr = calloc<Uint32>();
        try {
          sizePtr.value = 0;
          countPtr.value = 0;
          final probe = _getArray!(_gpuCounter, _pdhFmtDouble, sizePtr, countPtr, nullptr);
          if (probe == _pdhMoreData && sizePtr.value > 0) {
            final bufSize = sizePtr.value;
            final buf = calloc<Uint8>(bufSize);
            try {
              final readStatus = _getArray!(
                _gpuCounter,
                _pdhFmtDouble,
                sizePtr,
                countPtr,
                buf.cast<Void>(),
              );
              if (readStatus == 0 && countPtr.value > 0) {
                final items = buf.cast<_PdhFmtCounterValueItemDouble>();
                var sum = 0.0;
                var validCount = 0;
                for (var i = 0; i < countPtr.value; i++) {
                  final val = items[i].fmtValue;
                  if (val.cStatus == _pdhCStatusValidData || val.cStatus == _pdhCStatusNewData) {
                    if (val.doubleValue.isFinite && val.doubleValue >= 0) {
                      sum += val.doubleValue;
                      validCount++;
                    }
                  }
                }
                if (validCount > 0) {
                  gpuPercent = sum.clamp(0.0, 100.0);
                }
              }
            } finally {
              calloc.free(buf);
            }
          }
        } finally {
          calloc.free(sizePtr);
          calloc.free(countPtr);
        }
      }

      return (cpuPercent: cpuPercent, gpuPercent: gpuPercent);
    } catch (_) {
      return (cpuPercent: null, gpuPercent: null);
    }
  }
}

class Win32NativeBridge implements WindowsNativeBridge {
  static const Duration _minMetricsInterval = Duration(milliseconds: 750);

  final _PdhTelemetryReader _pdh = _PdhTelemetryReader();
  DateTime? _lastMetricsSampleAt;
  SystemMetricsSnapshot? _lastMetrics;

  int _prevIdleTime = 0;
  int _prevKernelTime = 0;
  int _prevUserTime = 0;
  bool _initialized = false;
  Window? _window;

  static const MethodChannel _hotkeyChannel = MethodChannel('orbit/hotkeys');
  static const int _modAlt = 0x0001;
  static const int _modControl = 0x0002;
  static const int _modShift = 0x0004;
  static const int _modWin = 0x0008;

  /// Tracks registered shortcuts in-process for collision detection.
  final Map<String, String> _registeredHotkeys = {};
  final Map<String, int> _hotkeyNativeIds = {};
  int _nextHotkeyId = 1;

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

  /// Strips classic Windows frame/caption style bits from the host HWND so
  /// resizing or focus changes can never re-introduce a white/silver titlebar.
  void _stripNonClientFrame(Window window) {
    try {
      final rawObj = window.nativeObject;
      if (rawObj.address == 0) return;
      final hwnd = HWND(rawObj.cast());
      final currentStyle = GetWindowLongPtr(hwnd, GWL_STYLE).value;
      final frameBits =
          WS_CAPTION | WS_THICKFRAME | WS_SYSMENU | WS_MINIMIZEBOX | WS_MAXIMIZEBOX;
      final stripped = currentStyle & ~frameBits;
      if (stripped != currentStyle) {
        SetWindowLongPtr(hwnd, GWL_STYLE, stripped);
        SetWindowPos(
          hwnd,
          HWND(nullptr),
          0,
          0,
          0,
          0,
          SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE,
        );
      }
    } catch (_) {
      // Best-effort safeguard; WndProc also suppresses WM_NCCALCSIZE/WM_NCPAINT/WM_NCACTIVATE.
    }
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
      _stripNonClientFrame(window);
    }
    // Seed CPU GetSystemTimes baseline so the first UI read reports a real delta.
    await readSystemMetrics();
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

    final isFullScreenWorkspace = mode == OverlayMode.fullscreen;
    final physicalRect = isFullScreenWorkspace
        ? await getPrimaryMonitorWorkArea()
        : await getPrimaryMonitorBounds();
    final dpr = _safeDevicePixelRatio();
    final logicalRect = Rect.fromLTWH(
      physicalRect.left / dpr,
      physicalRect.top / dpr,
      physicalRect.width / dpr,
      physicalRect.height / dpr,
    );
    final target = OrbitOverlayWindowSizes.rectForMode(mode, logicalRect);
    if (target == null) {
      window.hide();
      return;
    }

    // Orbit Full-Screen Mode behaves like a normal application window:
    // keeps the taskbar visible (rcWork), shows in taskbar/Alt-Tab, and
    // never forces always-on-top over other apps.
    if (isFullScreenWorkspace) {
      window.isAlwaysOnTop = false;
      window.isVisibleInTaskbar = true;
    } else {
      window.isAlwaysOnTop = true;
      window.isVisibleInTaskbar = false;
    }

    _stripNonClientFrame(window);
    window.setSize(Size(target.width, target.height).toNative(), false);
    window.position = Offset(target.left, target.top).toNative();
    _applyWindowCornerRegion(window, mode, target, dpr);
    window.show();
    if (mode == OverlayMode.dashboard || mode == OverlayMode.fullscreen) {
      window.focus();
    }
  }

  /// Clips the Win32 HWND itself to the exact rounded capsule/card shape so
  /// no opaque black background pixels ever appear outside rounded borders.
  void _applyWindowCornerRegion(
    Window window,
    OverlayMode mode,
    Rect logicalTarget,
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

      if (mode == OverlayMode.fullscreen) {
        setWindowRgn(hwnd.address, 0, 1);
        return;
      }

      final w = (logicalTarget.width * dpr).round();
      final h = (logicalTarget.height * dpr).round();
      final radiusPx = switch (mode) {
        OverlayMode.indicator => h, // full pill capsule
        OverlayMode.strip => (16 * dpr).round() * 2,
        OverlayMode.dashboard => (18 * dpr).round() * 2,
        _ => 0,
      };
      // Note: Windows takes ownership of the HRGN on success; do not delete it.
      final rgn = createRoundRectRgn(0, 0, w + 1, h + 1, radiusPx, radiusPx);
      if (rgn != 0) {
        setWindowRgn(hwnd.address, rgn, 1);
      }
    } catch (_) {
      // Non-fatal fallback on unsupported environments.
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
  Future<Rect> getPrimaryMonitorWorkArea() async {
    final pt = calloc<POINT>();
    final mi = calloc<MONITORINFO>();
    try {
      pt.ref.x = 0;
      pt.ref.y = 0;
      final hMonitor = MonitorFromPoint(pt.ref, MONITOR_DEFAULTTOPRIMARY);
      mi.ref.cbSize = sizeOf<MONITORINFO>();
      if (GetMonitorInfo(hMonitor, mi)) {
        final r = mi.ref.rcWork;
        return Rect.fromLTWH(
          r.left.toDouble(),
          r.top.toDouble(),
          (r.right - r.left).toDouble(),
          (r.bottom - r.top).toDouble(),
        );
      }
      return await getPrimaryMonitorBounds();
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

  int _fileTimeToInt(FILETIME ft) =>
      ((ft.dwHighDateTime & 0xFFFFFFFF) << 32) | (ft.dwLowDateTime & 0xFFFFFFFF);

  @override
  Future<SystemMetricsSnapshot> readSystemMetrics() async {
    final now = DateTime.now();
    // Guard against sub-second polling spikes across multiple widgets reusing the
    // same bridge instance without overwriting the CPU delta baseline.
    if (_lastMetrics != null &&
        _lastMetricsSampleAt != null &&
        now.difference(_lastMetricsSampleAt!) < _minMetricsInterval) {
      return _lastMetrics!;
    }

    double? cpuPercent;
    double? ramUsedGb;
    double? ramTotalGb;
    double? ramPercent;
    double? gpuPercent;

    // 1. Task Manager-aligned PDH telemetry (% Processor Utility & 3D GPU Engine %)
    final pdhSample = _pdh.sample();
    cpuPercent = pdhSample.cpuPercent;
    gpuPercent = pdhSample.gpuPercent;

    // 2. Exact RAM ratio & GetSystemTimes CPU fallback when PDH is unavailable/priming.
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
        ramPercent = totalBytes > 0
            ? (usedBytes * 100.0 / totalBytes).clamp(0.0, 100.0)
            : null;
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
          if (cpuPercent == null && totalSys > 0) {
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

    final snapshot = SystemMetricsSnapshot(
      cpuPercent: cpuPercent,
      ramUsedGb: ramUsedGb,
      ramTotalGb: ramTotalGb,
      ramPercent: ramPercent,
      gpuAvailable: gpuPercent != null,
      gpuPercent: gpuPercent,
      // Never fabricate GPU temperature readings (AGENTS.md §6).
      gpuTempAvailable: false,
      gpuTempCelsius: null,
      capturedAt: now,
    );
    _lastMetricsSampleAt = now;
    _lastMetrics = snapshot;
    return snapshot;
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

  ({int modifiers, int vkCode})? _parseHotkeyChord(String shortcut) {
    final parts = shortcut
        .toLowerCase()
        .split('+')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return null;

    var modifiers = 0;
    int? vkCode;

    for (final part in parts) {
      switch (part) {
        case 'ctrl':
        case 'control':
          modifiers |= _modControl;
        case 'alt':
          modifiers |= _modAlt;
        case 'shift':
          modifiers |= _modShift;
        case 'win':
        case 'windows':
        case 'meta':
        case 'super':
          modifiers |= _modWin;
        default:
          if (vkCode != null) return null;
          final parsed = _parseVirtualKey(part);
          if (parsed == null) return null;
          vkCode = parsed;
      }
    }

    if (vkCode == null) return null;
    return (modifiers: modifiers, vkCode: vkCode);
  }

  int? _parseVirtualKey(String key) {
    if (key.length == 1) {
      final code = key.codeUnitAt(0);
      if (code >= 0x61 && code <= 0x7A) {
        // a-z -> VK_A..VK_Z (0x41..0x5A)
        return code - 32;
      }
      if (code >= 0x30 && code <= 0x39) {
        // 0-9 -> VK_0..VK_9 (0x30..0x39)
        return code;
      }
    }
    if (key.startsWith('f') && key.length <= 3) {
      final fn = int.tryParse(key.substring(1));
      if (fn != null && fn >= 1 && fn <= 24) {
        return 0x70 + (fn - 1);
      }
    }
    return switch (key) {
      'space' => 0x20,
      'tab' => 0x09,
      'enter' || 'return' => 0x0D,
      'esc' || 'escape' => 0x1B,
      'backspace' => 0x08,
      'delete' || 'del' => 0x2E,
      'insert' || 'ins' => 0x2D,
      'home' => 0x24,
      'end' => 0x23,
      'pageup' || 'pgup' => 0x21,
      'pagedown' || 'pgdn' => 0x22,
      'up' => 0x26,
      'down' => 0x28,
      'left' => 0x25,
      'right' => 0x27,
      'capslock' => 0x14,
      'printscreen' => 0x2C,
      'pause' => 0x13,
      '-' || 'minus' => 0xBD,
      '=' || 'equal' || 'equals' => 0xBB,
      ',' || 'comma' => 0xBC,
      '.' || 'period' => 0xBE,
      '/' || 'slash' => 0xBF,
      ';' || 'semicolon' => 0xBA,
      "'" || 'quote' => 0xDE,
      '`' || 'backtick' || 'grave' => 0xC0,
      '[' || 'bracketleft' => 0xDB,
      ']' || 'bracketright' => 0xDD,
      r'\' || 'backslash' => 0xDC,
      _ => null,
    };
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

    final parsed = _parseHotkeyChord(trimmed);
    if (parsed == null) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.invalid,
        message: 'Unsupported or malformed hotkey chord: "$trimmed".',
      );
    }

    final nativeId = _hotkeyNativeIds[id] ?? _nextHotkeyId++;
    try {
      final res = await _hotkeyChannel.invokeMapMethod<Object?, Object?>(
        'registerHotkey',
        {
          'id': nativeId,
          'modifiers': parsed.modifiers,
          'vkCode': parsed.vkCode,
        },
      );
      final status = res?['status'] as String?;
      final errorCode = res?['errorCode'];
      if (status == 'registered') {
        _hotkeyNativeIds[id] = nativeId;
        _registeredHotkeys[id] = normalized;
        return HotkeyRegistrationResult(
          id: id,
          shortcut: trimmed,
          status: HotkeyStatus.registered,
        );
      }
      if (status == 'conflict') {
        return HotkeyRegistrationResult(
          id: id,
          shortcut: trimmed,
          status: HotkeyStatus.conflict,
          message: 'Shortcut is already registered by another application.',
        );
      }
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.error,
        message: errorCode == null
            ? 'Failed to register global hotkey.'
            : 'Failed to register global hotkey (error $errorCode).',
      );
    } on MissingPluginException {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.unavailable,
        message: 'Native global hotkey bridge is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.error,
        message: e.message ?? 'Failed to register global hotkey.',
      );
    } catch (_) {
      return HotkeyRegistrationResult(
        id: id,
        shortcut: trimmed,
        status: HotkeyStatus.error,
        message: 'Failed to register global hotkey.',
      );
    }
  }

  @override
  Future<bool> unregisterGlobalHotkey(String id) async {
    final nativeId = _hotkeyNativeIds[id];
    if (nativeId == null) {
      return _registeredHotkeys.remove(id) != null;
    }
    try {
      final res = await _hotkeyChannel.invokeMethod<bool>(
        'unregisterHotkey',
        {'id': nativeId},
      );
      _hotkeyNativeIds.remove(id);
      _registeredHotkeys.remove(id);
      return res ?? true;
    } on MissingPluginException {
      _hotkeyNativeIds.remove(id);
      _registeredHotkeys.remove(id);
      return false;
    } on PlatformException {
      _hotkeyNativeIds.remove(id);
      _registeredHotkeys.remove(id);
      return false;
    } catch (_) {
      _hotkeyNativeIds.remove(id);
      _registeredHotkeys.remove(id);
      return false;
    }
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

  static const MethodChannel _audioCaptureChannel =
      MethodChannel('orbit/audio_capture');

  @override
  Future<MicCaptureState> checkMicrophoneAvailability() async {
    try {
      final res = await _audioCaptureChannel
          .invokeMapMethod<Object?, Object?>('checkAvailability');
      final status = res?['status'] as String?;
      return switch (status) {
        'ok' => MicCaptureState.idle,
        'permissionDenied' => MicCaptureState.permissionDenied,
        'micUnavailable' => MicCaptureState.unavailable,
        'error' => MicCaptureState.error,
        _ => MicCaptureState.unavailable,
      };
    } on MissingPluginException {
      return MicCaptureState.unavailable;
    } on PlatformException {
      return MicCaptureState.unavailable;
    } catch (_) {
      return MicCaptureState.unavailable;
    }
  }

  @override
  Future<VoiceCaptureResult> startVoiceCapture() async {
    try {
      final res = await _audioCaptureChannel
          .invokeMapMethod<Object?, Object?>('startCapture');
      final status = res?['status'] as String?;
      final message = res?['message'] as String?;
      return switch (status) {
        'ok' => VoiceCaptureResult(
            state: MicCaptureState.listening,
            message: message,
          ),
        'permissionDenied' => VoiceCaptureResult(
            state: MicCaptureState.permissionDenied,
            message: message ??
                'Microphone permission denied. Enable access in Windows Privacy settings.',
          ),
        'micUnavailable' => VoiceCaptureResult(
            state: MicCaptureState.unavailable,
            message: message ?? 'Native audio capture is unavailable on this build.',
          ),
        _ => VoiceCaptureResult(
            state: MicCaptureState.error,
            message: message ?? 'Could not start microphone capture.',
          ),
      };
    } on MissingPluginException {
      return const VoiceCaptureResult(
        state: MicCaptureState.unavailable,
        message: 'Native audio capture is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return VoiceCaptureResult(
        state: MicCaptureState.error,
        message: e.message ?? 'Failed to start microphone capture.',
      );
    } catch (_) {
      return const VoiceCaptureResult(
        state: MicCaptureState.error,
        message: 'Failed to start microphone capture.',
      );
    }
  }

  @override
  Future<VoiceCaptureResult> stopVoiceCapture() async {
    try {
      final res = await _audioCaptureChannel
          .invokeMapMethod<Object?, Object?>('stopCapture');
      final status = res?['status'] as String?;
      final message = res?['message'] as String?;
      // Zero mutable transient audio bytes if returned; platform views may be read-only.
      final rawBytes = res?['wavBytes'];
      if (rawBytes is Uint8List && rawBytes.isNotEmpty) {
        try {
          rawBytes.fillRange(0, rawBytes.length, 0);
        } on UnsupportedError {
          // MethodChannel returned an unmodifiable byte view; drop reference safely.
        }
      }
      return switch (status) {
        'ok' => VoiceCaptureResult(
            state: MicCaptureState.idle,
            isFinal: true,
            message: message ?? 'Audio captured for transcription.',
          ),
        'empty' => VoiceCaptureResult(
            state: MicCaptureState.idle,
            message: message ?? 'No audio was captured.',
          ),
        'permissionDenied' => VoiceCaptureResult(
            state: MicCaptureState.permissionDenied,
            message: message ??
                'Microphone permission denied. Enable access in Windows Privacy settings.',
          ),
        'micUnavailable' => VoiceCaptureResult(
            state: MicCaptureState.unavailable,
            message: message ?? 'Native audio capture is unavailable on this build.',
          ),
        _ => VoiceCaptureResult(
            state: MicCaptureState.error,
            message: message ?? 'Microphone capture failed. Please retry.',
          ),
      };
    } on MissingPluginException {
      return const VoiceCaptureResult(
        state: MicCaptureState.unavailable,
        message: 'Native audio capture is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return VoiceCaptureResult(
        state: MicCaptureState.error,
        message: e.message ?? 'Failed to stop microphone capture.',
      );
    } catch (_) {
      return const VoiceCaptureResult(
        state: MicCaptureState.error,
        message: 'Failed to stop microphone capture.',
      );
    }
  }

  @override
  Future<void> cancelVoiceCapture() async {
    try {
      await _audioCaptureChannel.invokeMethod<void>('cancelCapture');
    } on MissingPluginException {
      // No native bridge registered; nothing to discard.
    } on PlatformException {
      // Best-effort cancellation.
    } catch (_) {
      // Best-effort cancellation.
    }
  }

  @override
  Future<List<DetectedIdeStatus>> detectAgenticIdes({
    Duration maxSignalAge = const Duration(seconds: 60),
  }) async {
    // Read-only safe detection: process executable names + optional local
    // status JSON files under %LOCALAPPDATA%\Orbit\status\<source>.json.
    // Never inspects credentials, tokens, chat histories, or source code.
    final running = _listRunningProcessNames();
    final now = DateTime.now().toUtc();
    final localAppData = Platform.environment['LOCALAPPDATA'];

    DetectedIdeStatus resolveApp({
      required String source,
      required bool Function(String exeName) matcher,
    }) {
      final isRunning = running.any(matcher);
      AgenticTaskState state = isRunning
          ? AgenticTaskState.idle
          : AgenticTaskState.unknown;
      String? label = isRunning ? 'Running' : 'Not running';
      DateTime? updatedAt = isRunning ? now : null;

      if (localAppData != null && localAppData.isNotEmpty) {
        try {
          final statusDir = Directory(p.join(localAppData, 'Orbit', 'status'));
          if (!statusDir.existsSync()) {
            return DetectedIdeStatus(
              source: source,
              isRunning: isRunning,
              state: state,
              label: label,
              updatedAt: updatedAt,
            );
          }
          final statusFile = File(p.join(statusDir.path, '$source.json'));
          if (statusFile.existsSync() && statusFile.lengthSync() <= 8192) {
            final decoded = jsonDecode(statusFile.readAsStringSync());
            if (decoded is Map<String, dynamic>) {
              final rawState = decoded['state'] as String?;
              final rawUpdated = decoded['updated_at'] as String?;
              final parsedTime = rawUpdated == null ? null : DateTime.tryParse(rawUpdated);
              final parsedState = switch (rawState?.trim().toLowerCase()) {
                'working' => AgenticTaskState.working,
                'awaiting_approval' ||
                'needs_input' ||
                'approval' ||
                'paused' =>
                  AgenticTaskState.awaitingApproval,
                'done' => AgenticTaskState.done,
                'idle' => AgenticTaskState.idle,
                'error' => AgenticTaskState.error,
                _ => AgenticTaskState.unknown,
              };
              final fresh = DetectedIdeStatus.resolveFreshState(
                parsedState,
                parsedTime,
                maxAge: maxSignalAge,
                now: now,
              );
              if (fresh != AgenticTaskState.unknown) {
                state = fresh;
                updatedAt = parsedTime;
                final rawLabel = decoded['label'];
                if (rawLabel is String && rawLabel.trim().isNotEmpty) {
                  label = rawLabel.trim();
                }
              }
            }
          }
        } catch (_) {
          // Malformed or unreadable optional status file falls back honestly.
        }
      }

      return DetectedIdeStatus(
        source: source,
        isRunning: isRunning,
        state: state,
        label: label,
        updatedAt: updatedAt,
      );
    }

    return [
      resolveApp(
        source: 'antigravity',
        matcher: (n) => n.contains('antigravity'),
      ),
      resolveApp(
        source: 'claude_desktop',
        matcher: (n) => n == 'claude.exe' || n.contains('claude desktop'),
      ),
      resolveApp(
        source: 'chatgpt_desktop',
        matcher: (n) => n == 'chatgpt.exe' || n.contains('chatgpt'),
      ),
    ];
  }

  static const String _appModelSystemAppDataPath =
      r'Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData';

  static final RegExp _validAumidPattern = RegExp(r'^[A-Za-z0-9.\-_]+![A-Za-z0-9.\-_]+$');

  static const Set<String> _blockedExecutableNames = {
    'cmd.exe',
    'powershell.exe',
    'pwsh.exe',
    'wscript.exe',
    'cscript.exe',
    'mshta.exe',
    'rundll32.exe',
    'bash.exe',
    'sh.exe',
  };

  /// Safe, pure Win32 read-only registry subkey enumeration (no shell commands).
  List<String> _enumerateRegistrySubkeys(HKEY root, String subKeyPath) {
    final results = <String>[];
    final hKeyPtr = calloc<Pointer<NativeType>>();
    final subKey = subKeyPath.toNativeUtf16().cast<Uint16>();
    try {
      final status = RegOpenKeyEx(
        root,
        PCWSTR(subKey.cast()),
        0,
        KEY_READ,
        hKeyPtr.cast(),
      );
      if (status != ERROR_SUCCESS) return results;
      final hKey = HKEY(hKeyPtr.value);
      final nameBuf = calloc<Uint16>(512);
      final nameLen = calloc<Uint32>();
      try {
        var index = 0;
        while (true) {
          nameLen.value = 512;
          final enumStatus = RegEnumKeyEx(
            hKey,
            index,
            PWSTR(nameBuf.cast()),
            nameLen,
            null,
            null,
            null,
          );
          if (enumStatus != ERROR_SUCCESS) break;
          final name = nameBuf.cast<Utf16>().toDartString(length: nameLen.value);
          if (name.isNotEmpty) {
            results.add(name);
          }
          index++;
        }
      } finally {
        calloc.free(nameBuf);
        calloc.free(nameLen);
        RegCloseKey(hKey);
      }
    } catch (_) {
      // Read-only lookup; fail closed with empty list.
    } finally {
      calloc.free(hKeyPtr);
      calloc.free(subKey);
    }
    return results;
  }

  /// Checks whether a URI protocol handler (e.g. `whatsapp`) is registered in HKCR.
  bool _isProtocolRegistered(String schemeWithColon) {
    if (!schemeWithColon.endsWith(':')) return false;
    final scheme = schemeWithColon.substring(0, schemeWithColon.length - 1).trim();
    if (scheme.isEmpty || !RegExp(r'^[A-Za-z0-9.\-+]+$').hasMatch(scheme)) {
      return false;
    }
    final hKeyPtr = calloc<Pointer<NativeType>>();
    final subKey = scheme.toNativeUtf16().cast<Uint16>();
    try {
      final status = RegOpenKeyEx(
        HKEY_CLASSES_ROOT,
        PCWSTR(subKey.cast()),
        0,
        KEY_READ,
        hKeyPtr.cast(),
      );
      if (status != ERROR_SUCCESS) return false;
      final hKey = HKEY(hKeyPtr.value);
      RegCloseKey(hKey);
      return true;
    } catch (_) {
      return false;
    } finally {
      calloc.free(hKeyPtr);
      calloc.free(subKey);
    }
  }

  /// Discovers installed MSIX / Microsoft Store App User Model IDs (AUMIDs) via
  /// HKCU AppModel\SystemAppData\<PFN>\SplashScreen without invoking any shell.
  List<String> _findStoreAppAumids(String cleanName, List<String> packageHints) {
    final pfnMatches = <String>[];
    final pfns = _enumerateRegistrySubkeys(HKEY_CURRENT_USER, _appModelSystemAppDataPath);
    final normalizedHints = {
      ...packageHints.map((h) => h.toLowerCase()),
      if (cleanName.length >= 3) cleanName.replaceAll(' ', ''),
    };
    for (final pfn in pfns) {
      final lowerPfn = pfn.toLowerCase();
      if (normalizedHints.any((hint) => hint.isNotEmpty && lowerPfn.contains(hint))) {
        pfnMatches.add(pfn);
      }
    }

    final exactAumids = <String>[];
    final appAumids = <String>[];
    final otherAumids = <String>[];
    for (final pfn in pfnMatches) {
      final splashPath = '$_appModelSystemAppDataPath\\$pfn\\SplashScreen';
      final aumids = _enumerateRegistrySubkeys(HKEY_CURRENT_USER, splashPath);
      for (final aumid in aumids) {
        if (!_validAumidPattern.hasMatch(aumid)) continue;
        final appId = aumid.split('!').last.toLowerCase();
        // Skip secondary helper entrypoints like SpotifyCli / Widget / Launcher.
        if (appId.endsWith('cli') ||
            appId.endsWith('widget') ||
            appId.endsWith('launcher')) {
          continue;
        }
        if (appId == cleanName.replaceAll(' ', '') ||
            packageHints.any((h) => appId == h.toLowerCase())) {
          exactAumids.add(aumid);
        } else if (appId == 'app') {
          appAumids.add(aumid);
        } else {
          otherAumids.add(aumid);
        }
      }
    }
    return [...exactAumids, ...appAumids, ...otherAumids];
  }

  /// Resolves an ordered, deduplicated list of safe launch candidates for an app.
  List<String> _resolveSafeAppCandidates(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    final cleanName = lower.endsWith('.exe')
        ? lower.substring(0, lower.length - 4).trim()
        : lower;

    final candidates = <String>[];
    void addCandidate(String? value) {
      if (value == null || value.isEmpty) return;
      if (!candidates.contains(value)) {
        candidates.add(value);
      }
    }

    // 1. Direct exact file path if it exists.
    final normalized = p.normalize(trimmed);
    if (File(normalized).existsSync()) {
      addCandidate(normalized);
      return candidates;
    }

    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    final appData = Platform.environment['APPDATA'] ?? '';
    final programFiles = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
    final programFilesX86 =
        Platform.environment['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';

    String? pJoinIfEnv(String base, List<String> parts) =>
        base.isEmpty ? null : p.joinAll([base, ...parts]);

    // Known app metadata: direct exe paths, Store package hints, and safe URI schemes.
    final canonicalKey = switch (cleanName) {
      'whatsapp' || 'whatsapp desktop' => 'whatsapp',
      'spotify' => 'spotify',
      'chrome' || 'google chrome' => 'chrome',
      'edge' || 'microsoft edge' => 'edge',
      'discord' => 'discord',
      'slack' => 'slack',
      'telegram' || 'telegram desktop' => 'telegram',
      'vs code' || 'vscode' || 'visual studio code' || 'code' => 'vscode',
      'antigravity' || 'antigravity ide' => 'antigravity',
      'claude' || 'claude desktop' => 'claude',
      'chatgpt' || 'chatgpt desktop' || 'chatgpt classic' => 'chatgpt',
      'notepad' => 'notepad',
      'calc' || 'calculator' => 'calculator',
      'explorer' || 'file explorer' => 'explorer',
      'terminal' || 'windows terminal' || 'wt' => 'terminal',
      'settings' || 'windows settings' => 'settings',
      'mspaint' || 'paint' => 'paint',
      'task manager' || 'taskmgr' => 'taskmgr',
      'store' || 'microsoft store' => 'store',
      'photos' => 'photos',
      'clock' => 'clock',
      'camera' => 'camera',
      'snipping tool' => 'snipping',
      _ => cleanName,
    };

    final knownExes = switch (canonicalKey) {
      'notepad' => [r'C:\Windows\System32\notepad.exe'],
      'calculator' => [r'C:\Windows\System32\calc.exe'],
      'paint' => [r'C:\Windows\System32\mspaint.exe'],
      'explorer' => [r'C:\Windows\explorer.exe'],
      'taskmgr' => [r'C:\Windows\System32\Taskmgr.exe'],
      'terminal' => [
          pJoinIfEnv(localAppData, ['Microsoft', 'WindowsApps', 'wt.exe']),
        ],
      'chrome' => [
          p.join(programFiles, 'Google', 'Chrome', 'Application', 'chrome.exe'),
          p.join(programFilesX86, 'Google', 'Chrome', 'Application', 'chrome.exe'),
          pJoinIfEnv(localAppData, ['Google', 'Chrome', 'Application', 'chrome.exe']),
        ],
      'edge' => [
          p.join(programFilesX86, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
          p.join(programFiles, 'Microsoft', 'Edge', 'Application', 'msedge.exe'),
        ],
      'vscode' => [
          pJoinIfEnv(localAppData, ['Programs', 'Microsoft VS Code', 'Code.exe']),
          p.join(programFiles, 'Microsoft VS Code', 'Code.exe'),
        ],
      'antigravity' => [
          pJoinIfEnv(localAppData, ['Programs', 'Antigravity', 'Antigravity.exe']),
          pJoinIfEnv(localAppData, ['Programs', 'Antigravity IDE', 'Antigravity IDE.exe']),
          pJoinIfEnv(localAppData, ['Programs', 'antigravity', 'Antigravity.exe']),
        ],
      'claude' => [
          pJoinIfEnv(localAppData, ['AnthropicClaude', 'claude.exe']),
          pJoinIfEnv(localAppData, ['Programs', 'Claude', 'Claude.exe']),
        ],
      'spotify' => [
          pJoinIfEnv(appData, ['Spotify', 'Spotify.exe']),
        ],
      'slack' => [
          pJoinIfEnv(localAppData, ['slack', 'slack.exe']),
        ],
      'telegram' => [
          pJoinIfEnv(appData, ['Telegram Desktop', 'Telegram.exe']),
        ],
      _ => const <String?>[],
    };

    for (final exe in knownExes) {
      if (exe != null && File(exe).existsSync()) {
        addCandidate(exe);
      }
    }

    // 2. Safe read-only lookup of user & system Start Menu .lnk shortcuts.
    final shortcutNames = <String>{
      cleanName,
      if (canonicalKey == 'vscode') 'visual studio code',
      if (canonicalKey == 'chrome') 'google chrome',
      if (canonicalKey == 'edge') 'microsoft edge',
      if (canonicalKey == 'antigravity') ...['antigravity', 'antigravity ide'],
      if (canonicalKey == 'chatgpt') ...['chatgpt', 'chatgpt classic'],
      if (canonicalKey == 'claude') ...['claude', 'claude desktop'],
      if (canonicalKey == 'terminal') ...['terminal', 'windows terminal'],
      if (canonicalKey == 'whatsapp') ...['whatsapp', 'whatsapp desktop'],
    };

    final startMenuDirs = <String>[
      if (appData.isNotEmpty)
        p.join(appData, 'Microsoft', 'Windows', 'Start Menu', 'Programs'),
      if (Platform.environment['ProgramData'] != null)
        p.join(
          Platform.environment['ProgramData']!,
          'Microsoft',
          'Windows',
          'Start Menu',
          'Programs',
        ),
    ];

    String? partialShortcut;
    for (final dirPath in startMenuDirs) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) continue;
      try {
        for (final entity in dir.listSync(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          if (p.extension(entity.path).toLowerCase() != '.lnk') continue;
          final base = p.basenameWithoutExtension(entity.path).toLowerCase();
          if (shortcutNames.contains(base)) {
            addCandidate(entity.path);
          } else if (partialShortcut == null &&
              cleanName.length >= 3 &&
              base.contains(cleanName)) {
            partialShortcut = entity.path;
          }
        }
      } catch (_) {
        // Ignore unreadable system subfolders safely.
      }
    }
    addCandidate(partialShortcut);

    // 3. Microsoft Store / MSIX UWP apps via AppModel\SystemAppData AUMIDs.
    final storeHints = switch (canonicalKey) {
      'whatsapp' => ['whatsappdesktop', 'whatsapp'],
      'spotify' => ['spotifymusic', 'spotify'],
      'discord' => ['discord'],
      'slack' => ['slackdesktop', 'slack'],
      'telegram' => ['telegramdesktop', 'telegram'],
      'claude' => ['anthropicpbc.claude', 'claude'],
      'chatgpt' => ['openai.chatgpt', 'chatgpt'],
      'notepad' => ['windowsnotepad', 'notepad'],
      'calculator' => ['windowscalculator', 'calculator'],
      'terminal' => ['windowsterminal', 'terminal'],
      'paint' => ['microsoft.paint', 'paint'],
      'photos' => ['windows.photos'],
      'clock' => ['windowsalarms'],
      'camera' => ['windowscamera'],
      'store' => ['windowsstore'],
      'snipping' => ['screensketch'],
      _ => const <String>[],
    };
    for (final aumid in _findStoreAppAumids(canonicalKey, storeHints)) {
      addCandidate('shell:AppsFolder\\$aumid');
    }

    // 4. Safe URI scheme aliases (verified registered in HKCR before use so an
    //    unregistered scheme never short-circuits before a Store app / shortcut).
    final schemeAliases = switch (canonicalKey) {
      'settings' => ['ms-settings:'],
      'store' => ['ms-windows-store:'],
      'photos' => ['ms-photos:'],
      'clock' => ['ms-clock:'],
      'camera' => ['microsoft.windows.camera:'],
      'snipping' => ['ms-screenclip:'],
      'whatsapp' => ['whatsapp:'],
      'spotify' => ['spotify:'],
      'telegram' => ['tg:'],
      'discord' => ['discord:'],
      'slack' => ['slack:'],
      _ => const <String>[],
    };
    for (final scheme in schemeAliases) {
      if (_isProtocolRegistered(scheme)) {
        addCandidate(scheme);
      }
    }

    return candidates;
  }

  bool _isBlockedExecutablePath(String value) {
    final lower = value.trim().toLowerCase();
    for (final blocked in _blockedExecutableNames) {
      if (lower == blocked || lower.endsWith('\\$blocked') || lower.endsWith('/$blocked')) {
        return true;
      }
    }
    return false;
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

    // Dedicated path for validated `draft_whatsapp_message` pre-filled URIs only.
    if (type == 'whatsapp_uri') {
      if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmed)) {
        return false;
      }
      final uri = Uri.tryParse(trimmed);
      if (uri == null || uri.scheme != 'whatsapp' || uri.host != 'send') {
        return false;
      }
      if (!_isProtocolRegistered('whatsapp:')) {
        return false;
      }
      return launchUrl(uri, mode: LaunchMode.externalApplication);
    }

    if (trimmed.contains('..') ||
        trimmed.contains('\u0000') ||
        trimmed.contains('\r') ||
        trimmed.contains('\n') ||
        RegExp(r'[;&|`$<>]').hasMatch(trimmed) ||
        RegExp(r'^(javascript|vbscript|file|cmd|powershell|ms-msdt|search-ms):',
                caseSensitive: false)
            .hasMatch(trimmed)) {
      return false;
    }
    if (_isBlockedExecutablePath(trimmed)) {
      return false;
    }

    final List<String> candidates;
    if (type == 'folder') {
      final normalized = p.normalize(trimmed);
      candidates = Directory(normalized).existsSync() ? [normalized] : const [];
    } else if (type == 'app') {
      candidates = _resolveSafeAppCandidates(trimmed);
    } else {
      final normalized = p.normalize(trimmed);
      candidates = File(normalized).existsSync() ? [normalized] : const [];
    }

    if (candidates.isEmpty) return false;

    final op = 'open'.toNativeUtf16();
    try {
      for (final resolved in candidates) {
        // Never allow any resolved alias/shortcut to invoke a blocked shell.
        if (_isBlockedExecutablePath(resolved)) continue;

        if (resolved.startsWith(r'shell:AppsFolder\')) {
          final aumid = resolved.substring(r'shell:AppsFolder\'.length);
          if (!_validAumidPattern.hasMatch(aumid)) continue;
          final explorer = r'C:\Windows\explorer.exe'.toNativeUtf16();
          final params = resolved.toNativeUtf16();
          try {
            final result = ShellExecute(
              null,
              PCWSTR(op.cast()),
              PCWSTR(explorer.cast()),
              PCWSTR(params.cast()),
              null,
              SW_SHOWNORMAL,
            );
            if (result.address > 32) return true;
          } finally {
            calloc.free(explorer);
            calloc.free(params);
          }
          continue;
        }

        final file = resolved.toNativeUtf16();
        try {
          final result = ShellExecute(
            null,
            PCWSTR(op.cast()),
            PCWSTR(file.cast()),
            null,
            null,
            SW_SHOWNORMAL,
          );
          if (result.address > 32) return true;
        } finally {
          calloc.free(file);
        }
      }
      return false;
    } finally {
      calloc.free(op);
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
