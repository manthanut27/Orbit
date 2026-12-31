import 'dart:convert';
import 'package:http/http.dart' as http;

/// Validated https URL check restricting Spotify external links to open.spotify.com.
bool isSafeSpotifyUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return false;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https') return false;
  return uri.host == 'open.spotify.com';
}

/// Validated https image URL check for album/playlist cover art.
bool isSafeSpotifyImageUrl(String? raw) {
  if (raw == null || raw.trim().isEmpty) return false;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https') return false;
  return uri.host.endsWith('.scdn.co') || uri.host.endsWith('.spotifycdn.com');
}

class SpotifyTrackSnapshot {
  final String title;
  final String artist;
  final String album;
  final String? albumArtUrl;
  final String? spotifyUrl;
  final bool isPlaying;
  final int progressMs;
  final int durationMs;

  const SpotifyTrackSnapshot({
    required this.title,
    required this.artist,
    required this.album,
    required this.isPlaying,
    required this.progressMs,
    required this.durationMs,
    this.albumArtUrl,
    this.spotifyUrl,
  });

  double get progressFraction {
    if (durationMs <= 0) return 0;
    return (progressMs / durationMs).clamp(0.0, 1.0);
  }

  static String formatDurationMs(int ms) {
    final totalSeconds = (ms / 1000).floor().clamp(0, 86400);
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

class SpotifyPlaylistSummary {
  final String id;
  final String name;
  final int trackCount;
  final String? imageUrl;
  final String? spotifyUrl;

  const SpotifyPlaylistSummary({
    required this.id,
    required this.name,
    required this.trackCount,
    this.imageUrl,
    this.spotifyUrl,
  });
}

enum SpotifyApiStatus {
  ok,
  nothingPlaying,
  unauthorized,
  premiumRequired,
  error,
}

class SpotifyApiResult<T> {
  final SpotifyApiStatus status;
  final T? data;
  final String? message;

  const SpotifyApiResult({
    required this.status,
    this.data,
    this.message,
  });
}

class SpotifyTokenRefreshResult {
  final String accessToken;
  final String? refreshToken;
  final int expiresIn;

  const SpotifyTokenRefreshResult({
    required this.accessToken,
    required this.expiresIn,
    this.refreshToken,
  });
}

/// Minimal Spotify Web API client using `package:http`.
/// Never logs tokens or sends tokens to the Orbit Fastify backend.
class SpotifyApiClient {
  static const _baseUrl = 'https://api.spotify.com/v1';
  static const _tokenUrl = 'https://accounts.spotify.com/api/token';
  final http.Client _http;

  SpotifyApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  /// Exchanges a PKCE authorization code for an access + refresh token pair.
  Future<SpotifyApiResult<SpotifyTokenRefreshResult>> exchangeCodeForToken({
    required String clientId,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    try {
      final response = await _http
          .post(
            Uri.parse(_tokenUrl),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'application/json',
            },
            body: {
              'grant_type': 'authorization_code',
              'code': code.trim(),
              'redirect_uri': redirectUri,
              'client_id': clientId.trim(),
              'code_verifier': codeVerifier,
            },
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify token exchange failed (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Unexpected Spotify token response.',
        );
      }
      final newAccess = (decoded['access_token'] as String?)?.trim() ?? '';
      if (newAccess.isEmpty) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify did not return an access token.',
        );
      }
      final newRefresh = (decoded['refresh_token'] as String?)?.trim();
      final expiresIn = (decoded['expires_in'] as num?)?.toInt() ?? 3600;
      return SpotifyApiResult(
        status: SpotifyApiStatus.ok,
        data: SpotifyTokenRefreshResult(
          accessToken: newAccess,
          refreshToken: newRefresh,
          expiresIn: expiresIn,
        ),
      );
    } catch (_) {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message: 'Could not reach Spotify to complete sign-in.',
      );
    }
  }

  /// Refreshes an expired Spotify PKCE access token without a client secret.
  Future<SpotifyApiResult<SpotifyTokenRefreshResult>> refreshAccessToken({
    required String clientId,
    required String refreshToken,
  }) async {
    try {
      final response = await _http
          .post(
            Uri.parse(_tokenUrl),
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
              'Accept': 'application/json',
            },
            body: {
              'grant_type': 'refresh_token',
              'refresh_token': refreshToken.trim(),
              'client_id': clientId.trim(),
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 400 || response.statusCode == 401) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.unauthorized,
          message: 'Spotify refresh token expired or revoked. Please reconnect.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify token refresh failed (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Unexpected Spotify token response.',
        );
      }
      final newAccess = (decoded['access_token'] as String?)?.trim() ?? '';
      if (newAccess.isEmpty) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify did not return a new access token.',
        );
      }
      final newRefresh = (decoded['refresh_token'] as String?)?.trim();
      final expiresIn = (decoded['expires_in'] as num?)?.toInt() ?? 3600;
      return SpotifyApiResult(
        status: SpotifyApiStatus.ok,
        data: SpotifyTokenRefreshResult(
          accessToken: newAccess,
          refreshToken: (newRefresh != null && newRefresh.isNotEmpty)
              ? newRefresh
              : null,
          expiresIn: expiresIn,
        ),
      );
    } catch (_) {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message: 'Could not reach Spotify token endpoint.',
      );
    }
  }

  Map<String, String> _headers(String accessToken) => {
        'Authorization': 'Bearer ${accessToken.trim()}',
        'Accept': 'application/json',
      };

  Future<SpotifyApiResult<SpotifyTrackSnapshot>> fetchCurrentPlayback(
    String accessToken,
  ) async {
    try {
      final response = await _http
          .get(
            Uri.parse('$_baseUrl/me/player'),
            headers: _headers(accessToken),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 204) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.nothingPlaying,
          message: 'Nothing currently playing on Spotify.',
        );
      }
      if (response.statusCode == 401) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.unauthorized,
          message: 'Spotify token expired or invalid. Reconnect to continue.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify playback request failed (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Unexpected Spotify response format.',
        );
      }

      final item = decoded['item'];
      if (item is! Map<String, dynamic>) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.nothingPlaying,
          message: 'Nothing currently playing on Spotify.',
        );
      }

      final title = (item['name'] as String?)?.trim() ?? 'Unknown Track';
      final rawArtists = item['artists'];
      final artistNames = <String>[];
      if (rawArtists is List) {
        for (final a in rawArtists) {
          if (a is Map<String, dynamic> && a['name'] is String) {
            artistNames.add((a['name'] as String).trim());
          }
        }
      }
      final albumObj = item['album'] is Map<String, dynamic>
          ? item['album'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final albumName = (albumObj['name'] as String?)?.trim() ?? 'Unknown Album';

      String? artUrl;
      final images = albumObj['images'];
      if (images is List && images.isNotEmpty && images.first is Map<String, dynamic>) {
        final candidate = (images.first as Map<String, dynamic>)['url'] as String?;
        if (isSafeSpotifyImageUrl(candidate)) {
          artUrl = candidate;
        }
      }

      String? spotifyUrl;
      final extUrls = item['external_urls'];
      if (extUrls is Map<String, dynamic>) {
        final candidate = extUrls['spotify'] as String?;
        if (isSafeSpotifyUrl(candidate)) {
          spotifyUrl = candidate;
        }
      }

      return SpotifyApiResult(
        status: SpotifyApiStatus.ok,
        data: SpotifyTrackSnapshot(
          title: title,
          artist: artistNames.isEmpty ? 'Unknown Artist' : artistNames.join(', '),
          album: albumName,
          albumArtUrl: artUrl,
          spotifyUrl: spotifyUrl,
          isPlaying: decoded['is_playing'] == true,
          progressMs: (decoded['progress_ms'] as num?)?.toInt() ?? 0,
          durationMs: (item['duration_ms'] as num?)?.toInt() ?? 0,
        ),
      );
    } catch (_) {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message: 'Could not reach Spotify Web API.',
      );
    }
  }

  Future<SpotifyApiResult<List<SpotifyPlaylistSummary>>> fetchUserPlaylists(
    String accessToken, {
    int limit = 20,
  }) async {
    final safeLimit = limit.clamp(1, 50);
    try {
      final response = await _http
          .get(
            Uri.parse('$_baseUrl/me/playlists?limit=$safeLimit'),
            headers: _headers(accessToken),
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 401) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.unauthorized,
          message: 'Spotify token expired or invalid. Reconnect to continue.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Failed to load Spotify playlists (HTTP ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      final items = decoded is Map<String, dynamic> ? decoded['items'] : null;
      if (items is! List) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.ok,
          data: [],
        );
      }

      final playlists = <SpotifyPlaylistSummary>[];
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final id = raw['id'] as String?;
        final name = (raw['name'] as String?)?.trim();
        if (id == null || id.isEmpty || name == null || name.isEmpty) continue;

        final tracksObj = raw['tracks'];
        final totalTracks = tracksObj is Map<String, dynamic>
            ? (tracksObj['total'] as num?)?.toInt() ?? 0
            : 0;

        String? imageUrl;
        final images = raw['images'];
        if (images is List && images.isNotEmpty && images.first is Map<String, dynamic>) {
          final candidate = (images.first as Map<String, dynamic>)['url'] as String?;
          if (isSafeSpotifyImageUrl(candidate)) {
            imageUrl = candidate;
          }
        }

        String? spotifyUrl;
        final extUrls = raw['external_urls'];
        if (extUrls is Map<String, dynamic>) {
          final candidate = extUrls['spotify'] as String?;
          if (isSafeSpotifyUrl(candidate)) {
            spotifyUrl = candidate;
          }
        }

        playlists.add(
          SpotifyPlaylistSummary(
            id: id,
            name: name,
            trackCount: totalTracks,
            imageUrl: imageUrl,
            spotifyUrl: spotifyUrl,
          ),
        );
      }

      return SpotifyApiResult(status: SpotifyApiStatus.ok, data: playlists);
    } catch (_) {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message: 'Could not reach Spotify Web API.',
      );
    }
  }

  Future<SpotifyApiStatus> _sendPlayerCommand(
    String accessToken,
    String method,
    String path,
  ) async {
    try {
      final uri = Uri.parse('$_baseUrl/me/player/$path');
      final response = await (method == 'PUT'
              ? _http.put(uri, headers: _headers(accessToken))
              : _http.post(uri, headers: _headers(accessToken)))
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 204 ||
          (response.statusCode >= 200 && response.statusCode < 300)) {
        return SpotifyApiStatus.ok;
      }
      if (response.statusCode == 401) return SpotifyApiStatus.unauthorized;
      if (response.statusCode == 403) return SpotifyApiStatus.premiumRequired;
      if (response.statusCode == 404) return SpotifyApiStatus.nothingPlaying;
      return SpotifyApiStatus.error;
    } catch (_) {
      return SpotifyApiStatus.error;
    }
  }

  Future<SpotifyApiStatus> togglePlayPause(
    String accessToken, {
    required bool isPlaying,
  }) =>
      _sendPlayerCommand(accessToken, 'PUT', isPlaying ? 'pause' : 'play');

  Future<SpotifyApiStatus> nextTrack(String accessToken) =>
      _sendPlayerCommand(accessToken, 'POST', 'next');

  Future<SpotifyApiStatus> previousTrack(String accessToken) =>
      _sendPlayerCommand(accessToken, 'POST', 'previous');
}
