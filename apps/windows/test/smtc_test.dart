import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_windows/platform/windows/smtc_service.dart';

void main() {
  group('SmtcTrackSnapshot', () {
    test('parses active Spotify SMTC session map cleanly', () {
      final snap = SmtcTrackSnapshot.fromMap({
        'available': true,
        'isPlaying': true,
        'title': 'Blinding Lights',
        'artist': 'The Weeknd',
        'album': 'After Hours',
        'sourceApp': 'SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify',
      });

      expect(snap.available, isTrue);
      expect(snap.hasTrack, isTrue);
      expect(snap.isPlaying, isTrue);
      expect(snap.isSpotify, isTrue);
      expect(snap.displaySource, 'Spotify');
      expect(snap.title, 'Blinding Lights');
      expect(snap.artist, 'The Weeknd');
      expect(snap.album, 'After Hours');
    });

    test('parses thumbnail bytes when provided', () {
      final bytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
      final snap = SmtcTrackSnapshot.fromMap({
        'available': true,
        'isPlaying': true,
        'title': 'Starboy',
        'artist': 'The Weeknd',
        'album': 'Starboy',
        'thumbnail': bytes,
      });

      expect(snap.thumbnail, isNotNull);
      expect(snap.thumbnail, equals(bytes));
    });

    test('handles null/unavailable session honestly without fabricating data', () {
      final empty = SmtcTrackSnapshot.fromMap(null);
      expect(empty.available, isFalse);
      expect(empty.hasTrack, isFalse);
      expect(empty.title, isEmpty);
      expect(empty.displaySource, 'Windows Media');
    });
  });

  group('SmtcService fallback', () {
    test('returns unavailable snapshot cleanly when native channel is absent', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const service = SmtcService();
      final snap = await service.getCurrentMedia();
      expect(snap.available, isFalse);
      expect(snap.hasTrack, isFalse);

      final ok = await service.sendAction('play_pause');
      expect(ok, isFalse);
    });
  });
}
