import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Zero-token snapshot of the active Windows media session (SMTC).
/// Works automatically for Spotify Desktop, Chrome, YouTube, VLC, etc.,
/// survives laptop restarts, and never requires OAuth tokens.
class SmtcTrackSnapshot {
  final bool available;
  final bool isPlaying;
  final String title;
  final String artist;
  final String album;
  final String sourceApp;
  final Uint8List? thumbnail;

  const SmtcTrackSnapshot({
    this.available = false,
    this.isPlaying = false,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.sourceApp = '',
    this.thumbnail,
  });

  bool get hasTrack => available && title.trim().isNotEmpty;

  bool get isSpotify => sourceApp.toLowerCase().contains('spotify');

  String get displaySource {
    if (isSpotify) return 'Spotify';
    if (sourceApp.isEmpty) return 'Windows Media';
    final cleaned = sourceApp.split('!').first.split('.').last;
    return cleaned.isEmpty ? 'Windows Media' : cleaned;
  }

  factory SmtcTrackSnapshot.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const SmtcTrackSnapshot();
    return SmtcTrackSnapshot(
      available: map['available'] == true,
      isPlaying: map['isPlaying'] == true,
      title: (map['title'] as String?)?.trim() ?? '',
      artist: (map['artist'] as String?)?.trim() ?? '',
      album: (map['album'] as String?)?.trim() ?? '',
      sourceApp: (map['sourceApp'] as String?)?.trim() ?? '',
      thumbnail: map['thumbnail'] is Uint8List ? map['thumbnail'] as Uint8List : null,
    );
  }
}

class SmtcService {
  static const _channel = MethodChannel('orbit/smtc');

  const SmtcService();

  Future<SmtcTrackSnapshot> getCurrentMedia() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'getCurrentMedia',
      );
      return SmtcTrackSnapshot.fromMap(raw);
    } on MissingPluginException {
      return const SmtcTrackSnapshot();
    } on PlatformException {
      return const SmtcTrackSnapshot();
    }
  }

  Future<bool> sendAction(String action) async {
    try {
      final ok = await _channel.invokeMethod<bool>('mediaAction', action);
      return ok == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

final smtcServiceProvider = Provider<SmtcService>((ref) => const SmtcService());

final smtcProvider = NotifierProvider<SmtcNotifier, SmtcTrackSnapshot>(
  SmtcNotifier.new,
);

class SmtcNotifier extends Notifier<SmtcTrackSnapshot> {
  Timer? _pollTimer;

  @override
  SmtcTrackSnapshot build() {
    ref.onDispose(() {
      _pollTimer?.cancel();
    });
    Future.microtask(() async {
      await refresh();
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
    });
    return const SmtcTrackSnapshot();
  }

  Future<void> refresh() async {
    final snap = await ref.read(smtcServiceProvider).getCurrentMedia();
    if (ref.mounted) {
      state = snap;
    }
  }

  Future<bool> togglePlayPause() => _send('play_pause');
  Future<bool> nextTrack() => _send('next');
  Future<bool> previousTrack() => _send('previous');

  Future<bool> _send(String action) async {
    final ok = await ref.read(smtcServiceProvider).sendAction(action);
    if (ok) {
      // Allow the worker thread a moment to toggle before reading fresh state.
      Future.delayed(const Duration(milliseconds: 250), () {
        if (ref.mounted) refresh();
      });
    }
    return ok;
  }
}
