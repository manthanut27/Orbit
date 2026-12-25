import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/security/secure_storage_service.dart';
import 'package:orbit_windows/features/spotify/spotify_service.dart';
import 'package:orbit_windows/features/spotify/spotify_widget.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';

void main() {
  group('SpotifyApiClient & URL validation', () {
    test('validates safe Spotify URLs and image hosts only', () {
      expect(isSafeSpotifyUrl('https://open.spotify.com/playlist/123'), isTrue);
      expect(isSafeSpotifyUrl('http://open.spotify.com/playlist/123'), isFalse);
      expect(isSafeSpotifyUrl('https://evil.example/playlist/123'), isFalse);
      expect(isSafeSpotifyUrl('javascript:alert(1)'), isFalse);

      expect(isSafeSpotifyImageUrl('https://i.scdn.co/image/abc'), isTrue);
      expect(isSafeSpotifyImageUrl('https://image-cdn-ak.spotifycdn.com/x'), isTrue);
      expect(isSafeSpotifyImageUrl('https://evil.example/img.png'), isFalse);
    });

    test('parses current playing track and handles 204 & 401 honestly', () async {
      final client = SpotifyApiClient(
        httpClient: MockClient((req) async {
          if (req.headers['Authorization'] == 'Bearer expired') {
            return http.Response('', 401);
          }
          if (req.headers['Authorization'] == 'Bearer idle') {
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode({
              'is_playing': true,
              'progress_ms': 62000,
              'item': {
                'name': 'Midnight City',
                'duration_ms': 244000,
                'artists': [
                  {'name': 'M83'},
                ],
                'album': {
                  'name': 'Hurry Up, We\'re Dreaming',
                  'images': [
                    {'url': 'https://i.scdn.co/image/cover123'},
                  ],
                },
                'external_urls': {
                  'spotify': 'https://open.spotify.com/track/abc',
                },
              },
            }),
            200,
          );
        }),
      );

      final playing = await client.fetchCurrentPlayback('valid');
      expect(playing.status, SpotifyApiStatus.ok);
      expect(playing.data?.title, 'Midnight City');
      expect(playing.data?.artist, 'M83');
      expect(playing.data?.album, 'Hurry Up, We\'re Dreaming');
      expect(playing.data?.isPlaying, isTrue);

      final idle = await client.fetchCurrentPlayback('idle');
      expect(idle.status, SpotifyApiStatus.nothingPlaying);

      final unauth = await client.fetchCurrentPlayback('expired');
      expect(unauth.status, SpotifyApiStatus.unauthorized);
    });

    test('parses user playlists and filters invalid URLs', () async {
      final client = SpotifyApiClient(
        httpClient: MockClient((req) async {
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'pl1',
                  'name': 'Deep Focus',
                  'tracks': {'total': 42},
                  'images': [
                    {'url': 'https://i.scdn.co/image/pl1'},
                  ],
                  'external_urls': {
                    'spotify': 'https://open.spotify.com/playlist/pl1',
                  },
                },
                {
                  'id': 'pl2',
                  'name': 'Unsafe Link',
                  'tracks': {'total': 5},
                  'images': [
                    {'url': 'https://evil.example/a.png'},
                  ],
                  'external_urls': {
                    'spotify': 'javascript:alert(1)',
                  },
                },
              ],
            }),
            200,
          );
        }),
      );

      final res = await client.fetchUserPlaylists('valid');
      expect(res.status, SpotifyApiStatus.ok);
      expect(res.data!.length, 2);
      expect(res.data![0].name, 'Deep Focus');
      expect(res.data![0].trackCount, 42);
      expect(res.data![0].spotifyUrl, 'https://open.spotify.com/playlist/pl1');
      expect(res.data![1].imageUrl, isNull);
      expect(res.data![1].spotifyUrl, isNull);
    });

    test('refreshes expired access token with PKCE refresh_token', () async {
      final client = SpotifyApiClient(
        httpClient: MockClient((req) async {
          if (req.body.contains('refresh_token=revoked')) {
            return http.Response('{"error":"invalid_grant"}', 400);
          }
          return http.Response(
            jsonEncode({
              'access_token': 'new_access_123',
              'refresh_token': 'new_refresh_456',
              'expires_in': 3600,
            }),
            200,
          );
        }),
      );

      final ok = await client.refreshAccessToken(
        clientId: 'client_abc',
        refreshToken: 'valid_refresh',
      );
      expect(ok.status, SpotifyApiStatus.ok);
      expect(ok.data?.accessToken, 'new_access_123');
      expect(ok.data?.refreshToken, 'new_refresh_456');

      final revoked = await client.refreshAccessToken(
        clientId: 'client_abc',
        refreshToken: 'revoked',
      );
      expect(revoked.status, SpotifyApiStatus.unauthorized);
    });
  });

  group('SpotifyWidget UI', () {
    testWidgets('renders disconnected empty state honestly', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(InMemorySecureStorageService()),
            nativeBridgeProvider.overrideWithValue(MockWindowsNativeBridge()),
          ],
          child: const MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: SpotifyWidget())),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('Windows Media'), findsOneWidget);
      expect(find.text('Playlists (Optional Spotify OAuth)'), findsOneWidget);
      await tester.tap(find.text('Playlists (Optional Spotify OAuth)'));
      await tester.pumpAndSettle();
      expect(find.text('Connect Spotify'), findsOneWidget);
    });
  });
}
