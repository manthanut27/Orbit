import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:url_launcher/url_launcher.dart';
import 'spotify_service.dart';

/// Official Spotify Authorization Code Flow with PKCE for desktop apps.
///
/// Requires zero client secret. Users enter their Spotify Client ID once,
/// register `http://127.0.0.1:43821/callback` in the Spotify Developer
/// Dashboard, approve once in their browser, and Orbit refreshes tokens
/// silently across restarts.
class SpotifyPkceSession {
  static const int callbackPort = 43821;
  static const String redirectUri = 'http://127.0.0.1:$callbackPort/callback';
  static const String scopes =
      'user-read-currently-playing user-read-playback-state '
      'user-modify-playback-state playlist-read-private '
      'playlist-read-collaborative';

  /// Generates a high-entropy URL-safe PKCE `code_verifier` (RFC 7636).
  static String generateCodeVerifier({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(64, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Generates a random URL-safe CSRF `state` value.
  static String generateState({Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Computes `BASE64URL(SHA256(ASCII(verifier)))` without padding (RFC 7636).
  static String computeCodeChallengeS256(String codeVerifier) {
    final digest = _sha256(ascii.encode(codeVerifier));
    return base64UrlEncode(digest).replaceAll('=', '');
  }

  /// Builds Spotify's official `/authorize` URI for PKCE.
  static Uri buildAuthorizeUri({
    required String clientId,
    required String codeChallenge,
    required String state,
    String redirect = redirectUri,
    String scope = scopes,
  }) {
    return Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': clientId.trim(),
      'response_type': 'code',
      'redirect_uri': redirect,
      'code_challenge_method': 'S256',
      'code_challenge': codeChallenge,
      'state': state,
      'scope': scope,
    });
  }

  /// Runs the full browser PKCE sign-in flow using a temporary loopback server.
  ///
  /// Never logs authorization codes, verifiers, or tokens.
  Future<SpotifyApiResult<SpotifyTokenRefreshResult>> authorize({
    required String clientId,
    required SpotifyApiClient apiClient,
    Duration timeout = const Duration(minutes: 2),
  }) async {
    final trimmedClientId = clientId.trim();
    if (trimmedClientId.isEmpty) {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message: 'Enter your Spotify Client ID first.',
      );
    }

    final verifier = generateCodeVerifier();
    final challenge = computeCodeChallengeS256(verifier);
    final expectedState = generateState();
    final authorizeUri = buildAuthorizeUri(
      clientId: trimmedClientId,
      codeChallenge: challenge,
      state: expectedState,
    );

    HttpServer? server;
    try {
      server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        callbackPort,
        shared: false,
      );
    } on SocketException {
      return const SpotifyApiResult(
        status: SpotifyApiStatus.error,
        message:
            'Port $callbackPort is busy. Close any other Spotify sign-in window and try again.',
      );
    }

    final completer = Completer<SpotifyApiResult<SpotifyTokenRefreshResult>>();
    final sub = server.listen((request) async {
      if (request.uri.path != '/callback') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final error = request.uri.queryParameters['error'];
      final returnedState = request.uri.queryParameters['state'];
      final code = request.uri.queryParameters['code'];

      if (error != null && error.isNotEmpty) {
        await _writeHtml(
          request.response,
          HttpStatus.ok,
          'Spotify sign-in cancelled',
          'You can close this tab and return to Orbit.',
        );
        if (!completer.isCompleted) {
          completer.complete(
            const SpotifyApiResult(
              status: SpotifyApiStatus.unauthorized,
              message: 'Spotify sign-in was cancelled.',
            ),
          );
        }
        return;
      }

      if (returnedState != expectedState || code == null || code.isEmpty) {
        await _writeHtml(
          request.response,
          HttpStatus.badRequest,
          'Sign-in verification failed',
          'State mismatch or missing code. Close this tab and retry in Orbit.',
        );
        if (!completer.isCompleted) {
          completer.complete(
            const SpotifyApiResult(
              status: SpotifyApiStatus.error,
              message: 'Spotify OAuth state verification failed.',
            ),
          );
        }
        return;
      }

      await _writeHtml(
        request.response,
        HttpStatus.ok,
        'Spotify connected to Orbit',
        'You can close this tab and return to Orbit.',
      );

      final exchanged = await apiClient.exchangeCodeForToken(
        clientId: trimmedClientId,
        code: code,
        codeVerifier: verifier,
        redirectUri: redirectUri,
      );
      if (!completer.isCompleted) {
        completer.complete(exchanged);
      }
    });

    try {
      final launched = await launchUrl(
        authorizeUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        return const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Could not open browser for Spotify sign-in.',
        );
      }
      return await completer.future.timeout(
        timeout,
        onTimeout: () => const SpotifyApiResult(
          status: SpotifyApiStatus.error,
          message: 'Spotify sign-in timed out. Please try again.',
        ),
      );
    } finally {
      await sub.cancel();
      await server.close(force: true);
    }
  }

  Future<void> _writeHtml(
    HttpResponse response,
    int statusCode,
    String heading,
    String body,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.html;
    response.write(
      '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Orbit — Spotify</title>'
      '<style>body{background:#000;color:#f5f5f7;font-family:system-ui,sans-serif;'
      'display:flex;align-items:center;justify-content:center;height:100vh;margin:0}'
      '.card{background:#121214;border:1px solid #2c2c2e;border-radius:16px;'
      'padding:28px 32px;text-align:center;max-width:360px}'
      'h1{font-size:18px;margin:0 0 8px}p{font-size:13px;color:#a1a1a6;margin:0}</style>'
      '</head><body><div class="card"><h1>$heading</h1><p>$body</p></div></body></html>',
    );
    await response.close();
  }
}

// Pure-Dart FIPS 180-4 SHA-256 (avoids adding a direct dependency on `crypto`).
Uint8List _sha256(List<int> input) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];

  int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  final bitLen = input.length * 8;
  final padded = BytesBuilder(copy: false)
    ..add(input)
    ..addByte(0x80);
  while ((padded.length + 8) % 64 != 0) {
    padded.addByte(0);
  }
  final lenBytes = ByteData(8)..setUint64(0, bitLen, Endian.big);
  padded.add(lenBytes.buffer.asUint8List());
  final data = ByteData.sublistView(padded.toBytes());

  var h0 = 0x6a09e667;
  var h1 = 0xbb67ae85;
  var h2 = 0x3c6ef372;
  var h3 = 0xa54ff53a;
  var h4 = 0x510e527f;
  var h5 = 0x9b05688c;
  var h6 = 0x1f83d9ab;
  var h7 = 0x5be0cd19;
  final w = Uint32List(64);

  for (var offset = 0; offset < data.lengthInBytes; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = data.getUint32(offset + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }

    var a = h0;
    var b = h1;
    var c = h2;
    var d = h3;
    var e = h4;
    var f = h5;
    var g = h6;
    var h = h7;

    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }

    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }

  final out = ByteData(32)
    ..setUint32(0, h0, Endian.big)
    ..setUint32(4, h1, Endian.big)
    ..setUint32(8, h2, Endian.big)
    ..setUint32(12, h3, Endian.big)
    ..setUint32(16, h4, Endian.big)
    ..setUint32(20, h5, Endian.big)
    ..setUint32(24, h6, Endian.big)
    ..setUint32(28, h7, Endian.big);
  return out.buffer.asUint8List();
}
