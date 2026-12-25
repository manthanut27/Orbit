import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'windows_native_bridge.dart';

/// Result of calling the native Windows `RegisterHotKey` bridge.
class HotkeyRegistrationResult {
  final int id;
  final HotkeyStatus status;
  final int? errorCode;
  final String? message;

  const HotkeyRegistrationResult({
    required this.id,
    required this.status,
    this.errorCode,
    this.message,
  });

  bool get isRegistered => status == HotkeyStatus.registered;
}

/// Thin Dart wrapper around `MethodChannel("orbit/hotkeys")`.
///
/// Mirrors Win32 `RegisterHotKey` semantics and reports honest [HotkeyStatus]
/// values (`registered`, `conflict`, `error`, `unavailable`).
class HotkeyService {
  static const String channelName = 'orbit/hotkeys';

  // Win32 modifier flags.
  static const int modAlt = 0x0001;
  static const int modControl = 0x0002;
  static const int modShift = 0x0004;
  static const int modWin = 0x0008;

  // Win32 virtual-key codes.
  static const int vkSpace = 0x20;
  static const int vkF23 = 0x86;

  // Copilot key: Win + Shift + F23 (id 1).
  static const int copilotHotkeyId = 1;
  static const int copilotModifiers = modWin | modShift;
  static const int copilotVkCode = vkF23;

  // Fallback voice hotkey: Ctrl + Alt + Space (id 2).
  static const int fallbackHotkeyId = 2;
  static const int fallbackModifiers = modControl | modAlt;
  static const int fallbackVkCode = vkSpace;

  final MethodChannel _channel;
  final StreamController<int> _pressedController =
      StreamController<int>.broadcast();
  bool _disposed = false;

  HotkeyService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(channelName) {
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  /// Broadcast stream emitting the registered hotkey `id` whenever Win32
  /// delivers `WM_HOTKEY` (including while Orbit is hidden in the tray).
  Stream<int> get onHotkeyPressed => _pressedController.stream;

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onHotkeyPressed' && !_disposed) {
      final args = call.arguments;
      int? id;
      if (args is Map) {
        final rawId = args['id'];
        if (rawId is int) {
          id = rawId;
        } else if (rawId is num) {
          id = rawId.toInt();
        }
      } else if (args is int) {
        id = args;
      }
      if (id != null) {
        _pressedController.add(id);
      }
    }
    return null;
  }

  /// Registers a global hotkey using `RegisterHotKey(hwnd, id, modifiers | MOD_NOREPEAT, vkCode)`.
  Future<HotkeyRegistrationResult> registerHotkey({
    required int id,
    required int modifiers,
    required int vkCode,
  }) async {
    try {
      final raw = await _channel.invokeMethod<Object?>(
        'registerHotkey',
        <String, Object>{
          'id': id,
          'modifiers': modifiers,
          'vkCode': vkCode,
        },
      );
      if (raw is Map) {
        final statusStr = (raw['status'] as String?) ?? 'error';
        final rawError = raw['errorCode'];
        final errorCode = rawError is int
            ? rawError
            : (rawError is num ? rawError.toInt() : null);
        final status = switch (statusStr) {
          'registered' => HotkeyStatus.registered,
          'conflict' => HotkeyStatus.conflict,
          'unavailable' => HotkeyStatus.unavailable,
          _ => HotkeyStatus.error,
        };
        return HotkeyRegistrationResult(
          id: id,
          status: status,
          errorCode: errorCode,
          message: raw['message'] as String?,
        );
      }
      return HotkeyRegistrationResult(
        id: id,
        status: HotkeyStatus.error,
        message: 'Unexpected response from native hotkey bridge.',
      );
    } on MissingPluginException {
      return HotkeyRegistrationResult(
        id: id,
        status: HotkeyStatus.unavailable,
        message: 'Global hotkey channel is unavailable on this platform.',
      );
    } on PlatformException catch (e) {
      return HotkeyRegistrationResult(
        id: id,
        status: HotkeyStatus.error,
        message: e.message ?? 'Failed to register global hotkey.',
      );
    }
  }

  /// Unregisters a single global hotkey by [id].
  Future<void> unregisterHotkey(int id) async {
    try {
      await _channel.invokeMethod<void>(
        'unregisterHotkey',
        <String, Object>{'id': id},
      );
    } on MissingPluginException {
      // Ignore on unsupported platforms.
    } on PlatformException {
      // Non-fatal during cleanup.
    }
  }

  /// Unregisters all global hotkeys registered by this window.
  Future<void> unregisterAll() async {
    try {
      await _channel.invokeMethod<void>('unregisterAll');
    } on MissingPluginException {
      // Ignore on unsupported platforms.
    } on PlatformException {
      // Non-fatal during cleanup.
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    _pressedController.close();
  }
}

/// Live registration status for Orbit's voice global hotkeys.
class VoiceHotkeyStatusState {
  final HotkeyStatus copilotStatus;
  final int? copilotErrorCode;
  final HotkeyStatus fallbackStatus;
  final int? fallbackErrorCode;

  const VoiceHotkeyStatusState({
    this.copilotStatus = HotkeyStatus.unavailable,
    this.copilotErrorCode,
    this.fallbackStatus = HotkeyStatus.unavailable,
    this.fallbackErrorCode,
  });

  bool get copilotHeldBySystem => copilotStatus == HotkeyStatus.conflict;
}

class VoiceHotkeyStatusNotifier extends Notifier<VoiceHotkeyStatusState> {
  @override
  VoiceHotkeyStatusState build() => const VoiceHotkeyStatusState();

  void update({
    required HotkeyRegistrationResult copilot,
    required HotkeyRegistrationResult fallback,
  }) {
    state = VoiceHotkeyStatusState(
      copilotStatus: copilot.status,
      copilotErrorCode: copilot.errorCode,
      fallbackStatus: fallback.status,
      fallbackErrorCode: fallback.errorCode,
    );
  }
}

final hotkeyServiceProvider = Provider<HotkeyService>((ref) {
  final service = HotkeyService();
  ref.onDispose(service.dispose);
  return service;
});

final voiceHotkeyStatusProvider =
    NotifierProvider<VoiceHotkeyStatusNotifier, VoiceHotkeyStatusState>(
  VoiceHotkeyStatusNotifier.new,
);
