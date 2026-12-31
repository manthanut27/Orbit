import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../ai/gemini_service.dart';
import 'gemini_audio_service.dart';
import 'voice_control_sheet.dart';

enum AudioCaptureStatus {
  ok,
  empty,
  micUnavailable,
  permissionDenied,
  error,
}

class AudioCaptureResult {
  final AudioCaptureStatus status;
  final Uint8List? wavBytes;
  final int? durationMs;
  final String? message;

  const AudioCaptureResult({
    required this.status,
    this.wavBytes,
    this.durationMs,
    this.message,
  });

  factory AudioCaptureResult.fromMap(Map<Object?, Object?>? map) {
    if (map == null) {
      return const AudioCaptureResult(
        status: AudioCaptureStatus.error,
        message: 'Empty response from audio capture bridge.',
      );
    }
    final rawStatus = map['status'] as String? ?? 'error';
    final status = switch (rawStatus) {
      'ok' => AudioCaptureStatus.ok,
      'empty' => AudioCaptureStatus.empty,
      'micUnavailable' => AudioCaptureStatus.micUnavailable,
      'permissionDenied' => AudioCaptureStatus.permissionDenied,
      _ => AudioCaptureStatus.error,
    };
    final rawBytes = map['wavBytes'];
    final wavBytes = rawBytes is Uint8List
        ? rawBytes
        : (rawBytes is List<int> ? Uint8List.fromList(rawBytes) : null);
    return AudioCaptureResult(
      status: status,
      wavBytes: wavBytes,
      durationMs: map['durationMs'] as int?,
      message: map['message'] as String?,
    );
  }
}

abstract class AudioCaptureClient {
  Future<AudioCaptureResult> checkAvailability();
  Future<AudioCaptureResult> startCapture();
  Future<AudioCaptureResult> stopCapture();
  Future<void> cancelCapture();
}

class MethodChannelAudioCaptureClient implements AudioCaptureClient {
  static const MethodChannel _channel = MethodChannel('orbit/audio_capture');

  const MethodChannelAudioCaptureClient();

  @override
  Future<AudioCaptureResult> checkAvailability() async {
    try {
      final res =
          await _channel.invokeMapMethod<Object?, Object?>('checkAvailability');
      return AudioCaptureResult.fromMap(res);
    } on MissingPluginException {
      return const AudioCaptureResult(
        status: AudioCaptureStatus.micUnavailable,
        message: 'Native audio capture is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return AudioCaptureResult(
        status: AudioCaptureStatus.error,
        message: e.message ?? 'Failed to check microphone availability.',
      );
    }
  }

  @override
  Future<AudioCaptureResult> startCapture() async {
    try {
      final res =
          await _channel.invokeMapMethod<Object?, Object?>('startCapture');
      return AudioCaptureResult.fromMap(res);
    } on MissingPluginException {
      return const AudioCaptureResult(
        status: AudioCaptureStatus.micUnavailable,
        message: 'Native audio capture is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return AudioCaptureResult(
        status: AudioCaptureStatus.error,
        message: e.message ?? 'Failed to start microphone capture.',
      );
    }
  }

  @override
  Future<AudioCaptureResult> stopCapture() async {
    try {
      final res =
          await _channel.invokeMapMethod<Object?, Object?>('stopCapture');
      return AudioCaptureResult.fromMap(res);
    } on MissingPluginException {
      return const AudioCaptureResult(
        status: AudioCaptureStatus.micUnavailable,
        message: 'Native audio capture is unavailable on this build.',
      );
    } on PlatformException catch (e) {
      return AudioCaptureResult(
        status: AudioCaptureStatus.error,
        message: e.message ?? 'Failed to stop microphone capture.',
      );
    }
  }

  @override
  Future<void> cancelCapture() async {
    try {
      await _channel.invokeMethod<void>('cancelCapture');
    } on MissingPluginException {
      // No native bridge registered; nothing to discard.
    } on PlatformException {
      // Best-effort cancellation.
    }
  }
}

typedef TranscribeWavFn = Future<String> Function(
  Uint8List wavBytes, {
  required String apiKey,
  String model,
});

/// Zeroes a transient byte buffer in place when mutable.
///
/// Flutter's `MethodChannel` decodes native byte arrays into unmodifiable
/// `Uint8List` views (`_UnmodifiableUint8ArrayView`), where `fillRange` throws
/// `UnsupportedError`. Safely ignore unmodifiable views so callers never crash.
void zeroBytesSafely(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return;
  try {
    bytes.fillRange(0, bytes.length, 0);
  } on UnsupportedError {
    // Platform-channel byte view is read-only; dropping the reference frees it.
  }
}

/// Coordinates in-memory Win32 microphone capture and client-side Gemini STT.
///
/// Audio bytes are kept strictly transient inside [stopAndTranscribe] and never
/// stored in state, SQLite, or logs.
class VoiceController extends ChangeNotifier {
  final AudioCaptureClient _captureClient;
  final TranscribeWavFn _transcribeWav;

  VoiceControlUiState _state = VoiceControlUiState.idle;
  String _transcript = '';
  String? _errorMessage;
  int? _lastDurationMs;
  bool _disposed = false;
  bool _cancelling = false;

  VoiceController({
    AudioCaptureClient? captureClient,
    GeminiAudioService? audioService,
    TranscribeWavFn? transcribeWav,
  })  : _captureClient = captureClient ?? const MethodChannelAudioCaptureClient(),
        _transcribeWav = transcribeWav ??
            (audioService ?? GeminiAudioService()).transcribeWav;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  VoiceControlUiState get state => _state;
  String get transcript => _transcript;
  String? get errorMessage => _errorMessage;
  int? get lastDurationMs => _lastDurationMs;
  bool get isListening => _state == VoiceControlUiState.listening;
  bool get isBusy =>
      _state == VoiceControlUiState.listening ||
      _state == VoiceControlUiState.transcribing;

  Future<bool> startListening() async {
    _errorMessage = null;
    _transcript = '';
    _lastDurationMs = null;

    final result = await _captureClient.startCapture();
    switch (result.status) {
      case AudioCaptureStatus.ok:
        _state = VoiceControlUiState.listening;
        _safeNotify();
        return true;
      case AudioCaptureStatus.micUnavailable:
        _state = VoiceControlUiState.micUnavailable;
        _errorMessage =
            result.message ?? 'No microphone device is available.';
        _safeNotify();
        return false;
      case AudioCaptureStatus.permissionDenied:
        _state = VoiceControlUiState.permissionDenied;
        _errorMessage = result.message ??
            'Microphone permission denied. Enable access in Windows Privacy settings.';
        _safeNotify();
        return false;
      case AudioCaptureStatus.empty:
      case AudioCaptureStatus.error:
        _state = VoiceControlUiState.error;
        _errorMessage =
            result.message ?? 'Could not start microphone capture.';
        _safeNotify();
        return false;
    }
  }

  Future<void> stopAndTranscribe({
    required String apiKey,
    String model = GeminiAudioService.defaultModel,
  }) async {
    if (_state != VoiceControlUiState.listening || _disposed) return;

    final capture = await _captureClient.stopCapture();
    if (_disposed) {
      zeroBytesSafely(capture.wavBytes);
      return;
    }
    switch (capture.status) {
      case AudioCaptureStatus.micUnavailable:
        _state = VoiceControlUiState.micUnavailable;
        _errorMessage =
            capture.message ?? 'No microphone device is available.';
        _safeNotify();
        return;
      case AudioCaptureStatus.permissionDenied:
        _state = VoiceControlUiState.permissionDenied;
        _errorMessage = capture.message ??
            'Microphone permission denied. Enable access in Windows Privacy settings.';
        _safeNotify();
        return;
      case AudioCaptureStatus.empty:
        _state = VoiceControlUiState.idle;
        _errorMessage = capture.message ?? 'No audio was captured.';
        _safeNotify();
        return;
      case AudioCaptureStatus.error:
        _state = VoiceControlUiState.error;
        _errorMessage =
            capture.message ?? 'Microphone capture failed. Please retry.';
        _safeNotify();
        return;
      case AudioCaptureStatus.ok:
        break;
    }

    Uint8List? wavBytes = capture.wavBytes;
    _lastDurationMs = capture.durationMs;
    if (wavBytes == null || wavBytes.length <= 44) {
      _state = VoiceControlUiState.idle;
      _errorMessage = 'No audio was captured.';
      _safeNotify();
      return;
    }

    _state = VoiceControlUiState.transcribing;
    _errorMessage = null;
    _safeNotify();

    try {
      final text = await _transcribeWav(
        wavBytes,
        apiKey: apiKey,
        model: model,
      );
      if (_disposed) return;
      _transcript = text.trim();
      _state = VoiceControlUiState.review;
      _errorMessage = null;
    } catch (e) {
      if (_disposed) return;
      _state = VoiceControlUiState.error;
      _errorMessage = redactApiKey(e.toString(), knownKey: apiKey);
    } finally {
      // Zero mutable transient audio buffer safely and release reference immediately.
      zeroBytesSafely(wavBytes);
      wavBytes = null;
      _safeNotify();
    }
  }

  Future<void> cancel() async {
    if (_cancelling) return;
    _cancelling = true;
    try {
      await _captureClient.cancelCapture();
      _state = VoiceControlUiState.idle;
      _transcript = '';
      _errorMessage = null;
      _lastDurationMs = null;
      _safeNotify();
    } finally {
      _cancelling = false;
    }
  }

  void updateTranscript(String value) {
    _transcript = value;
    _safeNotify();
  }

  void reset() {
    _state = VoiceControlUiState.idle;
    _transcript = '';
    _errorMessage = null;
    _lastDurationMs = null;
    _safeNotify();
  }
}
