import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/smtc_service.dart';
import '../../platform/windows/windows_native_bridge.dart';
import 'spotify_pkce_auth.dart';
import 'spotify_service.dart';

class SpotifyState {
  final bool isConnected;
  final bool isLoading;
  final SpotifyTrackSnapshot? currentTrack;
  final List<SpotifyPlaylistSummary> playlists;
  final String? statusMessage;
  final String? errorMessage;

  const SpotifyState({
    this.isConnected = false,
    this.isLoading = false,
    this.currentTrack,
    this.playlists = const [],
    this.statusMessage,
    this.errorMessage,
  });

  SpotifyState copyWith({
    bool? isConnected,
    bool? isLoading,
    SpotifyTrackSnapshot? currentTrack,
    bool clearTrack = false,
    List<SpotifyPlaylistSummary>? playlists,
    String? statusMessage,
    String? errorMessage,
    bool clearMessages = false,
  }) {
    return SpotifyState(
      isConnected: isConnected ?? this.isConnected,
      isLoading: isLoading ?? this.isLoading,
      currentTrack: clearTrack ? null : (currentTrack ?? this.currentTrack),
      playlists: playlists ?? this.playlists,
      statusMessage: clearMessages ? null : (statusMessage ?? this.statusMessage),
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final spotifyApiClientProvider = Provider<SpotifyApiClient>(
  (ref) => SpotifyApiClient(),
);

final spotifyProvider = NotifierProvider<SpotifyNotifier, SpotifyState>(
  SpotifyNotifier.new,
);

class SpotifyNotifier extends Notifier<SpotifyState> {
  String? _token;
  String? _refreshToken;
  String? _clientId;
  Timer? _pollTimer;
  Timer? _refreshTimer;

  String? get savedClientId => _clientId;

  @override
  SpotifyState build() {
    ref.onDispose(() {
      _pollTimer?.cancel();
      _refreshTimer?.cancel();
    });
    Future.microtask(_loadStoredToken);
    return const SpotifyState();
  }

  void _scheduleProactiveRefresh(int expiresInSeconds) {
    _refreshTimer?.cancel();
    if (_refreshToken == null ||
        _refreshToken!.isEmpty ||
        _clientId == null ||
        _clientId!.isEmpty) {
      return;
    }
    final refreshIn = (expiresInSeconds - 300).clamp(60, 3600);
    _refreshTimer = Timer(Duration(seconds: refreshIn), () async {
      await _tryAutoRefresh();
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_token != null && _token!.isNotEmpty) {
        refresh(silent: true, includePlaylists: false);
      }
    });
  }

  Future<void> _loadStoredToken() async {
    final storage = ref.read(secureStorageProvider);
    final stored = await storage.getSpotifyAccessToken();
    final storedRefresh = await storage.getSpotifyRefreshToken();
    final storedClientId = await storage.getSpotifyClientId();
    _refreshToken = storedRefresh?.trim();
    _clientId = storedClientId?.trim();

    if (stored != null && stored.trim().isNotEmpty) {
      _token = stored.trim();
      state = state.copyWith(isConnected: true, clearMessages: true);
      _startPolling();
      await refresh();
    } else if (_refreshToken != null &&
        _refreshToken!.isNotEmpty &&
        _clientId != null &&
        _clientId!.isNotEmpty) {
      state = state.copyWith(isConnected: true, clearMessages: true);
      final refreshed = await _tryAutoRefresh();
      if (refreshed) {
        _startPolling();
        await refresh();
      }
    }
  }

  Future<bool> _tryAutoRefresh() async {
    final refreshToken = _refreshToken;
    final clientId = _clientId;
    if (refreshToken == null ||
        refreshToken.isEmpty ||
        clientId == null ||
        clientId.isEmpty) {
      return false;
    }

    final res = await ref.read(spotifyApiClientProvider).refreshAccessToken(
          clientId: clientId,
          refreshToken: refreshToken,
        );
    if (res.status != SpotifyApiStatus.ok || res.data == null) {
      state = state.copyWith(
        isLoading: false,
        clearTrack: true,
        errorMessage: res.message ?? 'Spotify token expired. Please reconnect.',
      );
      return false;
    }

    final storage = ref.read(secureStorageProvider);
    _token = res.data!.accessToken;
    await storage.setSpotifyAccessToken(_token!);
    if (res.data!.refreshToken != null && res.data!.refreshToken!.isNotEmpty) {
      _refreshToken = res.data!.refreshToken!;
      await storage.setSpotifyRefreshToken(_refreshToken!);
    }
    _scheduleProactiveRefresh(res.data!.expiresIn);
    return true;
  }

  /// One-click Spotify Authorization Code Flow with PKCE (zero client secret).
  /// Saves Client ID once in Windows Credential Manager and auto-refreshes tokens.
  Future<void> signInWithPkce(String rawClientId) async {
    final trimmedClientId = rawClientId.trim().isNotEmpty
        ? rawClientId.trim()
        : (_clientId ?? '');
    if (trimmedClientId.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Enter your Spotify Client ID once to sign in.',
      );
      return;
    }

    final storage = ref.read(secureStorageProvider);
    await storage.setSpotifyClientId(trimmedClientId);
    _clientId = trimmedClientId;

    state = state.copyWith(
      isLoading: true,
      statusMessage: 'Finish signing in via your browser…',
      clearMessages: false,
    );

    final res = await SpotifyPkceSession().authorize(
      clientId: trimmedClientId,
      apiClient: ref.read(spotifyApiClientProvider),
    );
    if (res.status != SpotifyApiStatus.ok || res.data == null) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: res.message ?? 'Spotify sign-in failed.',
      );
      return;
    }

    _token = res.data!.accessToken;
    await storage.setSpotifyAccessToken(_token!);
    if (res.data!.refreshToken != null && res.data!.refreshToken!.isNotEmpty) {
      _refreshToken = res.data!.refreshToken!;
      await storage.setSpotifyRefreshToken(_refreshToken!);
    }
    _scheduleProactiveRefresh(res.data!.expiresIn);
    state = state.copyWith(isConnected: true, isLoading: false, clearMessages: true);
    _startPolling();
    await refresh();
  }

  Future<void> connectWithToken(
    String rawToken, {
    String rawRefreshToken = '',
    String rawClientId = '',
  }) async {
    final trimmed = rawToken.trim();
    final trimmedRefresh = rawRefreshToken.trim();
    final trimmedClientId = rawClientId.trim();
    if (trimmed.isEmpty && (trimmedRefresh.isEmpty || trimmedClientId.isEmpty)) {
      state = state.copyWith(
        errorMessage: 'Paste a Spotify access token (or Client ID + Refresh Token).',
      );
      return;
    }
    final storage = ref.read(secureStorageProvider);
    if (trimmed.isNotEmpty) {
      await storage.setSpotifyAccessToken(trimmed);
      _token = trimmed;
    }
    if (trimmedRefresh.isNotEmpty) {
      await storage.setSpotifyRefreshToken(trimmedRefresh);
      _refreshToken = trimmedRefresh;
    }
    if (trimmedClientId.isNotEmpty) {
      await storage.setSpotifyClientId(trimmedClientId);
      _clientId = trimmedClientId;
    }
    state = state.copyWith(isConnected: true, clearMessages: true);
    if ((_token == null || _token!.isEmpty) &&
        _refreshToken != null &&
        _clientId != null) {
      final ok = await _tryAutoRefresh();
      if (!ok) return;
    }
    _startPolling();
    await refresh();
  }

  Future<void> disconnect() async {
    _pollTimer?.cancel();
    _refreshTimer?.cancel();
    await ref.read(secureStorageProvider).deleteSpotifyAccessToken();
    _token = null;
    _refreshToken = null;
    // Keep _clientId cached in memory & Credential Manager so user enters it once.
    state = const SpotifyState(
      isConnected: false,
      statusMessage: 'Spotify disconnected (Client ID saved).',
    );
  }

  Future<void> refresh({bool silent = false, bool includePlaylists = true}) async {
    var token = _token;
    if (token == null || token.isEmpty) return;

    if (!silent) {
      state = state.copyWith(isLoading: true, clearMessages: true);
    }
    final api = ref.read(spotifyApiClientProvider);

    var playbackRes = await api.fetchCurrentPlayback(token);
    if (playbackRes.status == SpotifyApiStatus.unauthorized) {
      final refreshed = await _tryAutoRefresh();
      if (!refreshed) {
        _pollTimer?.cancel();
        state = state.copyWith(
          isLoading: false,
          clearTrack: true,
          errorMessage: playbackRes.message,
        );
        return;
      }
      token = _token!;
      playbackRes = await api.fetchCurrentPlayback(token);
    }

    final playlistRes =
        includePlaylists ? await api.fetchUserPlaylists(token) : null;

    final nextStatusMessage =
        playbackRes.status == SpotifyApiStatus.nothingPlaying
            ? playbackRes.message
            : null;
    final nextErrorMessage = playbackRes.status == SpotifyApiStatus.error
        ? playbackRes.message
        : (playlistRes?.status == SpotifyApiStatus.error
            ? playlistRes!.message
            : null);

    state = SpotifyState(
      isConnected: state.isConnected,
      isLoading: false,
      currentTrack: playbackRes.status == SpotifyApiStatus.nothingPlaying
          ? null
          : (playbackRes.data ?? state.currentTrack),
      playlists: playlistRes?.data ?? state.playlists,
      statusMessage: nextStatusMessage,
      errorMessage: nextErrorMessage,
    );
  }

  Future<void> togglePlayPause() async {
    final bridge = ref.read(nativeBridgeProvider);
    final token = _token;
    final currentlyPlaying = state.currentTrack?.isPlaying ?? false;

    if (token == null || token.isEmpty) {
      await bridge.sendMediaAction(MediaControlAction.playPause);
      return;
    }

    final status = await ref
        .read(spotifyApiClientProvider)
        .togglePlayPause(token, isPlaying: currentlyPlaying);
    if (status == SpotifyApiStatus.premiumRequired ||
        status == SpotifyApiStatus.nothingPlaying ||
        status == SpotifyApiStatus.error) {
      // Free accounts or inactive device fall back cleanly to Win32 media keys.
      await bridge.sendMediaAction(MediaControlAction.playPause);
      if (status == SpotifyApiStatus.premiumRequired) {
        state = state.copyWith(
          statusMessage: 'Used Windows media key (Spotify Web API needs Premium).',
        );
      }
      return;
    }
    if (status == SpotifyApiStatus.unauthorized) {
      state = state.copyWith(
        errorMessage: 'Spotify token expired. Reconnect to control playback.',
      );
      return;
    }
    await refresh();
  }

  Future<void> nextTrack() async {
    final bridge = ref.read(nativeBridgeProvider);
    final token = _token;
    if (token == null || token.isEmpty) {
      await bridge.sendMediaAction(MediaControlAction.next);
      return;
    }
    final status = await ref.read(spotifyApiClientProvider).nextTrack(token);
    if (status == SpotifyApiStatus.premiumRequired ||
        status == SpotifyApiStatus.nothingPlaying ||
        status == SpotifyApiStatus.error) {
      await bridge.sendMediaAction(MediaControlAction.next);
      return;
    }
    await refresh();
  }

  Future<void> previousTrack() async {
    final bridge = ref.read(nativeBridgeProvider);
    final token = _token;
    if (token == null || token.isEmpty) {
      await bridge.sendMediaAction(MediaControlAction.previous);
      return;
    }
    final status = await ref.read(spotifyApiClientProvider).previousTrack(token);
    if (status == SpotifyApiStatus.premiumRequired ||
        status == SpotifyApiStatus.nothingPlaying ||
        status == SpotifyApiStatus.error) {
      await bridge.sendMediaAction(MediaControlAction.previous);
      return;
    }
    await refresh();
  }

  Future<void> openSpotifyUrl(String? rawUrl) async {
    if (!isSafeSpotifyUrl(rawUrl)) return;
    await ref.read(nativeBridgeProvider).launchTarget(type: 'url', target: rawUrl!);
  }
}

/// Dashboard widget showcasing Spotify now-playing album/track, playback
/// controls (with Win32 media-key fallback), and stored user playlists.
class SpotifyWidget extends ConsumerStatefulWidget {
  const SpotifyWidget({super.key});

  @override
  ConsumerState<SpotifyWidget> createState() => _SpotifyWidgetState();
}

class _SpotifyWidgetState extends ConsumerState<SpotifyWidget> {
  final _tokenCtrl = TextEditingController();
  final _refreshCtrl = TextEditingController();
  final _clientIdCtrl = TextEditingController();
  bool _showConnectInput = false;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _refreshCtrl.dispose();
    _clientIdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sp = ref.watch(spotifyProvider);
    final smtc = ref.watch(smtcProvider);
    final notifier = ref.read(spotifyProvider.notifier);
    final smtcNotifier = ref.read(smtcProvider.notifier);

    final showSmtc = !sp.isConnected || sp.currentTrack == null;
    final badgeLabel = sp.isConnected
        ? 'Connected'
        : (smtc.hasTrack ? 'Windows Media (${smtc.displaySource})' : 'Windows Media');
    final badgeActive = sp.isConnected || smtc.hasTrack;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.album_outlined, size: 16, color: OrbitTokens.statusDone),
            const SizedBox(width: 6),
            const Text('Spotify', style: OrbitTokens.typeH3),
            const SizedBox(width: 6),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeActive
                      ? OrbitTokens.statusDone.withValues(alpha: 0.14)
                      : OrbitTokens.borderSubtle.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
                ),
                child: Text(
                  badgeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: badgeActive
                        ? OrbitTokens.statusDone
                        : OrbitTokens.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (sp.isConnected) ...[
              IconButton(
                tooltip: 'Refresh Spotify',
                icon: const Icon(Icons.refresh, size: 15),
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                padding: EdgeInsets.zero,
                onPressed: sp.isLoading ? null : notifier.refresh,
              ),
              IconButton(
                tooltip: 'Disconnect Spotify',
                icon: const Icon(Icons.link_off, size: 15),
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                padding: EdgeInsets.zero,
                onPressed: notifier.disconnect,
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (showSmtc)
          _buildSmtcNowPlaying(
            smtc,
            smtcNotifier,
            notifier,
            spotifyArtUrl: sp.currentTrack?.albumArtUrl,
          ),
        if (!sp.isConnected) ...[
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              dense: true,
              title: const Text(
                'Playlists (Optional Spotify OAuth)',
                style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
              ),
              children: [_buildDisconnectedView(notifier)],
            ),
          ),
        ] else ...[
          if (!showSmtc) _buildNowPlaying(sp, smtc, notifier),
          const SizedBox(height: 10),
          _buildPlaylists(sp, notifier),
        ],
        if (sp.errorMessage != null && !smtc.hasTrack) ...[
          const SizedBox(height: 6),
          Text(
            sp.errorMessage!,
            style: const TextStyle(fontSize: 11, color: OrbitTokens.statusError),
          ),
        ] else if (sp.statusMessage != null && !smtc.hasTrack) ...[
          const SizedBox(height: 6),
          Text(
            sp.statusMessage!,
            style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
        ],
      ],
    );
  }

  Widget _buildSmtcNowPlaying(
    SmtcTrackSnapshot smtc,
    SmtcNotifier smtcNotifier,
    SpotifyNotifier fallbackNotifier, {
    String? spotifyArtUrl,
  }) {
    final subtitle = smtc.hasTrack
        ? [
            if (smtc.artist.isNotEmpty) smtc.artist,
            if (smtc.album.isNotEmpty) smtc.album,
          ].join(' · ')
        : 'Open Spotify or any media app (zero login required)';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: OrbitTokens.bgElevated,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OrbitAlbumArt(
                smtcThumbnail: smtc.thumbnail,
                spotifyArtUrl: spotifyArtUrl,
                size: 52,
                borderRadius: 8,
                iconSize: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      smtc.hasTrack ? smtc.title : 'Nothing playing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: OrbitTokens.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: OrbitTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(Icons.skip_previous, size: 18),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: () async {
                  if (!await smtcNotifier.previousTrack()) {
                    await fallbackNotifier.previousTrack();
                  }
                },
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                tooltip: smtc.isPlaying ? 'Pause' : 'Play',
                style: IconButton.styleFrom(
                  backgroundColor: OrbitTokens.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                icon: Icon(
                  smtc.isPlaying ? Icons.pause : Icons.play_arrow,
                  size: 18,
                ),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: () async {
                  if (!await smtcNotifier.togglePlayPause()) {
                    await fallbackNotifier.togglePlayPause();
                  }
                },
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.skip_next, size: 18),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: () async {
                  if (!await smtcNotifier.nextTrack()) {
                    await fallbackNotifier.nextTrack();
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDisconnectedView(SpotifyNotifier notifier) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: OrbitTokens.bgElevated,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Connect Spotify to view your active album, playback controls, and playlists. Token is stored locally in Windows Credential Manager.',
            style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
          const SizedBox(height: 8),
          if (_showConnectInput) ...[
            TextField(
              controller: _clientIdCtrl,
              decoration: const InputDecoration(
                hintText: 'Spotify Client ID (entered once)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Redirect URI: ${SpotifyPkceSession.redirectUri}',
              style: TextStyle(fontSize: 10, color: OrbitTokens.textMuted),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    await notifier.signInWithPkce(_clientIdCtrl.text);
                  },
                  icon: const Icon(Icons.login, size: 14),
                  label: const Text('Sign in with Spotify'),
                ),
                TextButton(
                  onPressed: () => setState(() => _showConnectInput = false),
                  child: const Text('Cancel'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _tokenCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Or paste access token manually (optional)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _refreshCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'Or paste PKCE refresh token (optional)',
                isDense: true,
              ),
            ),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: () async {
                final token = _tokenCtrl.text;
                final refresh = _refreshCtrl.text;
                final clientId = _clientIdCtrl.text;
                _tokenCtrl.clear();
                _refreshCtrl.clear();
                await notifier.connectWithToken(
                  token,
                  rawRefreshToken: refresh,
                  rawClientId: clientId,
                );
              },
              child: const Text('Save Manual Token'),
            ),
          ] else ...[
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: () => setState(() => _showConnectInput = true),
                  icon: const Icon(Icons.music_note, size: 14),
                  label: const Text('Connect Spotify'),
                ),
                OutlinedButton(
                  onPressed: notifier.togglePlayPause,
                  child: const Text('Media Key Play/Pause'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNowPlaying(
    SpotifyState sp,
    SmtcTrackSnapshot smtc,
    SpotifyNotifier notifier,
  ) {
    final track = sp.currentTrack;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: OrbitTokens.bgElevated,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              OrbitAlbumArt(
                smtcThumbnail: smtc.thumbnail,
                spotifyArtUrl: track?.albumArtUrl,
                size: 46,
                borderRadius: 6,
                iconSize: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track?.title ?? 'Nothing playing',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: OrbitTokens.textPrimary,
                      ),
                    ),
                    Text(
                      track != null
                          ? '${track.artist} · ${track.album}'
                          : 'Start playback in Spotify',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: OrbitTokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(Icons.skip_previous, size: 18),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: notifier.previousTrack,
              ),
              IconButton.filled(
                tooltip: (track?.isPlaying ?? false) ? 'Pause' : 'Play',
                style: IconButton.styleFrom(
                  backgroundColor: OrbitTokens.accentPrimary,
                  foregroundColor: Colors.black,
                ),
                icon: Icon(
                  (track?.isPlaying ?? false) ? Icons.pause : Icons.play_arrow,
                  size: 18,
                ),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: notifier.togglePlayPause,
              ),
              IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.skip_next, size: 18),
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                onPressed: notifier.nextTrack,
              ),
            ],
          ),
          if (track != null && track.durationMs > 0) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: track.progressFraction,
                minHeight: 3,
                backgroundColor: OrbitTokens.borderHairline,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  OrbitTokens.accentPrimary,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  SpotifyTrackSnapshot.formatDurationMs(track.progressMs),
                  style: OrbitTokens.tabularStyle(
                    fontSize: 10,
                    color: OrbitTokens.textMuted,
                  ),
                ),
                Text(
                  SpotifyTrackSnapshot.formatDurationMs(track.durationMs),
                  style: OrbitTokens.tabularStyle(
                    fontSize: 10,
                    color: OrbitTokens.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlaylists(SpotifyState sp, SpotifyNotifier notifier) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your Playlists (${sp.playlists.length})',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: OrbitTokens.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        if (sp.playlists.isEmpty)
          const Text(
            'No playlists loaded yet.',
            style: TextStyle(fontSize: 11, color: OrbitTokens.textMuted),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: sp.playlists.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (context, index) {
                final pl = sp.playlists[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: pl.spotifyUrl != null
                      ? () => notifier.openSpotifyUrl(pl.spotifyUrl)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: OrbitTokens.bgElevated,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: OrbitTokens.borderHairline),
                    ),
                    child: Row(
                      children: [
                        OrbitAlbumArt(
                          spotifyArtUrl: pl.imageUrl,
                          size: 28,
                          borderRadius: 4,
                          iconSize: 14,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: OrbitTokens.textPrimary,
                                ),
                              ),
                              Text(
                                '${pl.trackCount} tracks',
                                style: OrbitTokens.tabularStyle(
                                  fontSize: 10,
                                  color: OrbitTokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (pl.spotifyUrl != null)
                          const Icon(
                            Icons.open_in_new,
                            size: 13,
                            color: OrbitTokens.textSecondary,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

}

/// Rounded album-art thumbnail with deterministic fallback order:
/// 1. Local Windows SMTC thumbnail bytes (`Image.memory`)
/// 2. Safe Spotify CDN cover URL (`Image.network`, guarded by `isSafeSpotifyImageUrl`)
/// 3. Compact rounded music-note placeholder
class OrbitAlbumArt extends StatelessWidget {
  final Uint8List? smtcThumbnail;
  final String? spotifyArtUrl;
  final double size;
  final double borderRadius;
  final double iconSize;

  const OrbitAlbumArt({
    super.key,
    this.smtcThumbnail,
    this.spotifyArtUrl,
    required this.size,
    required this.borderRadius,
    this.iconSize = 16,
  });

  @override
  Widget build(BuildContext context) {
    final safeUrl =
        isSafeSpotifyImageUrl(spotifyArtUrl) ? spotifyArtUrl!.trim() : null;
    final hasMemory = smtcThumbnail != null && smtcThumbnail!.isNotEmpty;

    Widget buildNetworkOrPlaceholder() {
      if (safeUrl == null) return _placeholder();
      return Image.network(
        safeUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(),
      );
    }

    final Widget content = hasMemory
        ? Image.memory(
            smtcThumbnail!,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => buildNetworkOrPlaceholder(),
          )
        : buildNetworkOrPlaceholder();

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: content,
      ),
    );
  }

  Widget _placeholder() {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: OrbitTokens.bgCanvas,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Center(
        child: Icon(
          Icons.music_note,
          size: iconSize,
          color: OrbitTokens.textMuted,
        ),
      ),
    );
  }
}
