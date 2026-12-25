import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import '../../platform/windows/windows_native_bridge.dart';

enum WallpaperPlaybackState {
  liveAc,
  pausedOnBattery,
  pausedLowBattery,
  pausedManual,
  staticFallback,
  mediaError,
}

class WallpaperValidationResult {
  final bool isValid;
  final String? errorMessage;
  final String? extension;
  final bool isVideo;

  const WallpaperValidationResult._({
    required this.isValid,
    this.errorMessage,
    this.extension,
    this.isVideo = false,
  });

  const WallpaperValidationResult.valid({
    required String extension,
    required bool isVideo,
  }) : this._(isValid: true, extension: extension, isVideo: isVideo);

  const WallpaperValidationResult.invalid(String message)
      : this._(isValid: false, errorMessage: message);
}

/// Validates user-selected local live wallpaper media strictly before playback
/// (path traversal, executable rejection, allowlisted format, magic bytes, 50 MiB cap).
class WallpaperMediaValidator {
  static const int maxBytes = 50 * 1024 * 1024; // 50 MiB

  static const Set<String> allowedVideoExtensions = {'.mp4', '.webm'};
  static const Set<String> allowedImageExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  };
  static const Set<String> blockedExecutableExtensions = {
    '.exe',
    '.bat',
    '.ps1',
    '.cmd',
    '.js',
    '.vbs',
    '.msi',
    '.dll',
    '.scr',
    '.com',
  };

  static WallpaperValidationResult validate({
    required String path,
    int? sizeBytes,
    List<int>? headerBytes,
  }) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return const WallpaperValidationResult.invalid('Wallpaper path cannot be empty.');
    }
    if (trimmed.contains('\u0000')) {
      return const WallpaperValidationResult.invalid('Invalid characters in wallpaper path.');
    }
    final normalized = trimmed.replaceAll('\\', '/');
    final segments = normalized.split('/');
    if (segments.any((s) => s == '..')) {
      return const WallpaperValidationResult.invalid('Path traversal is not allowed.');
    }

    final lower = normalized.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    if (dotIndex < 0) {
      return const WallpaperValidationResult.invalid('Wallpaper file must have an extension.');
    }
    final ext = lower.substring(dotIndex);

    if (blockedExecutableExtensions.contains(ext)) {
      return WallpaperValidationResult.invalid(
        'Executable files ($ext) cannot be used as wallpapers.',
      );
    }

    final isVideo = allowedVideoExtensions.contains(ext);
    final isImage = allowedImageExtensions.contains(ext);
    if (!isVideo && !isImage) {
      return WallpaperValidationResult.invalid(
        'Unsupported wallpaper format ($ext). Use mp4, webm, png, jpg, or webp.',
      );
    }

    if (sizeBytes != null) {
      if (sizeBytes < 0) {
        return const WallpaperValidationResult.invalid('Invalid wallpaper file size.');
      }
      if (sizeBytes > maxBytes) {
        return const WallpaperValidationResult.invalid(
          'Wallpaper exceeds the 50 MiB limit.',
        );
      }
    }

    if (headerBytes != null && !_matchesMagicBytes(ext, headerBytes)) {
      return WallpaperValidationResult.invalid(
        'File contents do not match the declared $ext format.',
      );
    }

    return WallpaperValidationResult.valid(extension: ext, isVideo: isVideo);
  }

  static bool _matchesMagicBytes(String ext, List<int> b) {
    if (ext == '.png') {
      return b.length >= 8 &&
          b[0] == 0x89 &&
          b[1] == 0x50 &&
          b[2] == 0x4E &&
          b[3] == 0x47 &&
          b[4] == 0x0D &&
          b[5] == 0x0A &&
          b[6] == 0x1A &&
          b[7] == 0x0A;
    }
    if (ext == '.jpg' || ext == '.jpeg') {
      return b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF;
    }
    if (ext == '.webp') {
      return b.length >= 12 &&
          b[0] == 0x52 && // R
          b[1] == 0x49 && // I
          b[2] == 0x46 && // F
          b[3] == 0x46 && // F
          b[8] == 0x57 && // W
          b[9] == 0x45 && // E
          b[10] == 0x42 && // B
          b[11] == 0x50; // P
    }
    if (ext == '.mp4') {
      return b.length >= 8 &&
          b[4] == 0x66 && // f
          b[5] == 0x74 && // t
          b[6] == 0x79 && // y
          b[7] == 0x70; // p
    }
    if (ext == '.webm') {
      return b.length >= 4 &&
          b[0] == 0x1A &&
          b[1] == 0x45 &&
          b[2] == 0xDF &&
          b[3] == 0xA3;
    }
    return false;
  }
}

class WallpaperState {
  final WallpaperPlaybackState playbackState;
  final String? selectedPath;
  final bool isVideo;
  final bool manualPaused;
  final bool pauseOnBattery;
  final int lowBatteryThreshold;
  final String? errorMessage;

  const WallpaperState({
    this.playbackState = WallpaperPlaybackState.staticFallback,
    this.selectedPath,
    this.isVideo = false,
    this.manualPaused = false,
    this.pauseOnBattery = true,
    this.lowBatteryThreshold = 20,
    this.errorMessage,
  });

  bool get hasImageWallpaper =>
      selectedPath != null &&
      !isVideo &&
      playbackState != WallpaperPlaybackState.mediaError;

  bool get hasVideoWallpaper =>
      selectedPath != null &&
      isVideo &&
      playbackState != WallpaperPlaybackState.mediaError;

  WallpaperState copyWith({
    WallpaperPlaybackState? playbackState,
    String? selectedPath,
    bool clearSelectedPath = false,
    bool? isVideo,
    bool? manualPaused,
    bool? pauseOnBattery,
    int? lowBatteryThreshold,
    String? errorMessage,
    bool clearError = false,
  }) =>
      WallpaperState(
        playbackState: playbackState ?? this.playbackState,
        selectedPath: clearSelectedPath ? null : (selectedPath ?? this.selectedPath),
        isVideo: isVideo ?? this.isVideo,
        manualPaused: manualPaused ?? this.manualPaused,
        pauseOnBattery: pauseOnBattery ?? this.pauseOnBattery,
        lowBatteryThreshold: lowBatteryThreshold ?? this.lowBatteryThreshold,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      );
}

class WallpaperController extends Notifier<WallpaperState> {
  static const String prefKeyPath = 'orbit_wallpaper_path';
  static const String prefKeyIsVideo = 'orbit_wallpaper_is_video';
  static const String prefKeyPauseOnBattery = 'orbit_wallpaper_pause_on_battery';
  static const String prefKeyLowBatteryThreshold = 'orbit_wallpaper_low_battery_threshold';

  /// Honest disclosure: `pubspec.yaml` does not include `video_player_win` or `media_kit`.
  static const String videoPlaybackUnavailableNotice =
      'Video selected — requires video_player_win/media_kit to loop frames';

  @override
  WallpaperState build() => const WallpaperState();

  /// Loads persisted wallpaper preferences and re-validates any saved local file.
  /// Falls back silently if `SharedPreferences` is unavailable (e.g. headless tests).
  Future<void> restorePersisted({PowerStatus? power}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPause = prefs.getBool(prefKeyPauseOnBattery) ?? true;
      final savedThreshold = (prefs.getInt(prefKeyLowBatteryThreshold) ?? 20).clamp(5, 50);
      final savedPath = prefs.getString(prefKeyPath);

      state = state.copyWith(
        pauseOnBattery: savedPause,
        lowBatteryThreshold: savedThreshold,
      );

      if (savedPath == null || savedPath.trim().isEmpty) return;

      final file = File(savedPath.trim());
      if (!file.existsSync()) {
        state = state.copyWith(
          clearSelectedPath: true,
          isVideo: false,
          playbackState: WallpaperPlaybackState.staticFallback,
          clearError: true,
        );
        return;
      }

      await selectMediaFile(
        savedPath.trim(),
        power: power ?? const PowerStatus.unavailable(),
      );
    } catch (_) {
      // Graceful fallback when shared_preferences platform channel is unavailable.
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final path = state.selectedPath;
      if (path == null || path.isEmpty) {
        await prefs.remove(prefKeyPath);
        await prefs.remove(prefKeyIsVideo);
      } else {
        await prefs.setString(prefKeyPath, path);
        await prefs.setBool(prefKeyIsVideo, state.isVideo);
      }
      await prefs.setBool(prefKeyPauseOnBattery, state.pauseOnBattery);
      await prefs.setInt(prefKeyLowBatteryThreshold, state.lowBatteryThreshold);
    } catch (_) {
      // Graceful fallback when shared_preferences platform channel is unavailable.
    }
  }

  /// Reads size + first 16 header bytes from disk and validates through [WallpaperMediaValidator].
  Future<WallpaperValidationResult> selectMediaFile(
    String path, {
    required PowerStatus power,
  }) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) {
      return selectMedia(path: trimmed, power: power);
    }

    // Run path & extension checks before touching the filesystem.
    final preCheck = WallpaperMediaValidator.validate(path: trimmed);
    if (!preCheck.isValid) {
      state = state.copyWith(
        playbackState: WallpaperPlaybackState.mediaError,
        errorMessage: preCheck.errorMessage,
      );
      return preCheck;
    }

    try {
      final file = File(trimmed);
      if (!file.existsSync()) {
        const res = WallpaperValidationResult.invalid('Selected file does not exist.');
        state = state.copyWith(
          playbackState: WallpaperPlaybackState.mediaError,
          errorMessage: res.errorMessage,
        );
        return res;
      }
      final stat = file.statSync();
      final header = _readHeaderBytes(file, 16);
      return selectMedia(
        path: trimmed,
        sizeBytes: stat.size,
        headerBytes: header,
        power: power,
      );
    } on FileSystemException catch (e) {
      final res = WallpaperValidationResult.invalid('Unable to read file: ${e.message}');
      state = state.copyWith(
        playbackState: WallpaperPlaybackState.mediaError,
        errorMessage: res.errorMessage,
      );
      return res;
    }
  }

  static List<int> _readHeaderBytes(File file, int count) {
    final raf = file.openSync();
    try {
      return raf.readSync(count);
    } finally {
      raf.closeSync();
    }
  }

  /// Computes playback state from power telemetry and user policy without fabricating
  /// battery readings on desktops where [PowerStatus.isAvailable] is `false`.
  static WallpaperPlaybackState resolvePlaybackState({
    required bool hasValidVideo,
    required bool manualPaused,
    required bool pauseOnBattery,
    required int lowBatteryThreshold,
    required PowerStatus power,
  }) {
    if (!hasValidVideo) return WallpaperPlaybackState.staticFallback;
    if (manualPaused) return WallpaperPlaybackState.pausedManual;
    if (!power.isAvailable) return WallpaperPlaybackState.staticFallback;
    if (power.isOnAc) return WallpaperPlaybackState.liveAc;
    if (pauseOnBattery) {
      if (power.batteryPercent != null &&
          power.batteryPercent! <= lowBatteryThreshold) {
        return WallpaperPlaybackState.pausedLowBattery;
      }
      return WallpaperPlaybackState.pausedOnBattery;
    }
    return WallpaperPlaybackState.liveAc;
  }

  WallpaperValidationResult selectMedia({
    required String path,
    int? sizeBytes,
    List<int>? headerBytes,
    required PowerStatus power,
  }) {
    final result = WallpaperMediaValidator.validate(
      path: path,
      sizeBytes: sizeBytes,
      headerBytes: headerBytes,
    );
    if (!result.isValid) {
      state = state.copyWith(
        playbackState: WallpaperPlaybackState.mediaError,
        errorMessage: result.errorMessage,
      );
      return result;
    }

    final nextPlayback = resolvePlaybackState(
      hasValidVideo: result.isVideo,
      manualPaused: state.manualPaused,
      pauseOnBattery: state.pauseOnBattery,
      lowBatteryThreshold: state.lowBatteryThreshold,
      power: power,
    );
    state = state.copyWith(
      selectedPath: path.trim(),
      isVideo: result.isVideo,
      playbackState: nextPlayback,
      clearError: true,
    );
    _persist();
    return result;
  }

  void clearToStatic() {
    state = state.copyWith(
      clearSelectedPath: true,
      isVideo: false,
      playbackState: WallpaperPlaybackState.staticFallback,
      clearError: true,
    );
    _persist();
  }

  void onPowerChanged(PowerStatus power) {
    if (state.playbackState == WallpaperPlaybackState.mediaError) return;
    state = state.copyWith(
      playbackState: resolvePlaybackState(
        hasValidVideo: state.selectedPath != null && state.isVideo,
        manualPaused: state.manualPaused,
        pauseOnBattery: state.pauseOnBattery,
        lowBatteryThreshold: state.lowBatteryThreshold,
        power: power,
      ),
    );
  }

  void setManualPaused(bool paused, {required PowerStatus power}) {
    state = state.copyWith(
      manualPaused: paused,
      playbackState: resolvePlaybackState(
        hasValidVideo: state.selectedPath != null && state.isVideo,
        manualPaused: paused,
        pauseOnBattery: state.pauseOnBattery,
        lowBatteryThreshold: state.lowBatteryThreshold,
        power: power,
      ),
    );
  }

  void setPauseOnBattery(bool enabled, {required PowerStatus power}) {
    state = state.copyWith(
      pauseOnBattery: enabled,
      playbackState: resolvePlaybackState(
        hasValidVideo: state.selectedPath != null && state.isVideo,
        manualPaused: state.manualPaused,
        pauseOnBattery: enabled,
        lowBatteryThreshold: state.lowBatteryThreshold,
        power: power,
      ),
    );
    _persist();
  }

  void setLowBatteryThreshold(int threshold, {required PowerStatus power}) {
    final clamped = threshold.clamp(5, 50);
    state = state.copyWith(
      lowBatteryThreshold: clamped,
      playbackState: resolvePlaybackState(
        hasValidVideo: state.selectedPath != null && state.isVideo,
        manualPaused: state.manualPaused,
        pauseOnBattery: state.pauseOnBattery,
        lowBatteryThreshold: clamped,
        power: power,
      ),
    );
    _persist();
  }
}

final wallpaperControllerProvider =
    NotifierProvider<WallpaperController, WallpaperState>(
  WallpaperController.new,
);
