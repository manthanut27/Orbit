import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';
import '../errors/orbit_error.dart';

typedef CredWriteFn = Win32Result<bool> Function(
  Pointer<CREDENTIAL> credential,
  int flags,
);

abstract class SecureStorageService {
  Future<String?> getGeminiApiKey();
  Future<void> setGeminiApiKey(String key);
  Future<void> deleteGeminiApiKey();
  Future<String?> getSpotifyAccessToken();
  Future<void> setSpotifyAccessToken(String token);
  Future<void> deleteSpotifyAccessToken();
  Future<String?> getSpotifyRefreshToken();
  Future<void> setSpotifyRefreshToken(String token);
  Future<String?> getSpotifyClientId();
  Future<void> setSpotifyClientId(String clientId);
  Future<String> getOrCreateDatabaseKey();
}

/// Stores secrets directly in Windows Credential Manager via Win32 Advapi32
/// (CredRead / CredWrite / CredDelete), avoiding C++ ATL dependencies.
class WindowsSecureStorageService implements SecureStorageService {
  static const _geminiKeyTarget = 'OrbitCompanion/gemini_api_key';
  static const _spotifyTokenTarget = 'OrbitCompanion/spotify_access_token';
  static const _spotifyRefreshTarget = 'OrbitCompanion/spotify_refresh_token';
  static const _spotifyClientIdTarget = 'OrbitCompanion/spotify_client_id';
  static const _dbKeyTarget = 'OrbitCompanion/sqlite_cipher_key';

  final CredWriteFn _credWrite;

  WindowsSecureStorageService({CredWriteFn? credWrite})
      : _credWrite = credWrite ?? CredWrite;

  String? _readCredential(String targetName) {
    final targetPtr = targetName.toNativeUtf16();
    final credPtr = calloc<Pointer<CREDENTIAL>>();
    try {
      final res = CredRead(PCWSTR(targetPtr.cast()), CRED_TYPE_GENERIC, credPtr);
      if (!res.value) return null;
      try {
        final cred = credPtr.value.ref;
        final size = cred.CredentialBlobSize;
        if (size == 0 || cred.CredentialBlob == nullptr) return null;
        final bytes = cred.CredentialBlob.asTypedList(size);
        return utf8.decode(bytes);
      } finally {
        CredFree(credPtr.value);
      }
    } finally {
      calloc.free(targetPtr);
      calloc.free(credPtr);
    }
  }

  void _writeCredential(String targetName, String value) {
    final targetPtr = targetName.toNativeUtf16();
    final userPtr = 'orbit'.toNativeUtf16();
    final encoded = utf8.encode(value);
    final blobPtr = calloc<Uint8>(encoded.length);
    blobPtr.asTypedList(encoded.length).setAll(0, encoded);
    final cred = calloc<CREDENTIAL>();
    try {
      cred.ref.Type = CRED_TYPE_GENERIC;
      cred.ref.TargetName = PWSTR(targetPtr.cast());
      cred.ref.UserName = PWSTR(userPtr.cast());
      cred.ref.CredentialBlobSize = encoded.length;
      cred.ref.CredentialBlob = blobPtr;
      cred.ref.Persist = CRED_PERSIST_LOCAL_MACHINE;
      final res = _credWrite(cred, 0);
      if (!res.value) {
        throw OrbitError(
          code: 'SECURE_STORAGE_WRITE_FAILED',
          message:
              'Failed to save credential "$targetName" to Windows Credential Manager '
              '(Win32 error ${res.error}). Please retry or check Credential Manager permissions.',
        );
      }
    } finally {
      calloc.free(targetPtr);
      calloc.free(userPtr);
      calloc.free(blobPtr);
      calloc.free(cred);
    }
  }

  void _deleteCredential(String targetName) {
    final targetPtr = targetName.toNativeUtf16();
    try {
      CredDelete(PCWSTR(targetPtr.cast()), CRED_TYPE_GENERIC);
    } finally {
      calloc.free(targetPtr);
    }
  }

  @override
  Future<String?> getGeminiApiKey() async => _readCredential(_geminiKeyTarget);

  @override
  Future<void> setGeminiApiKey(String key) async =>
      _writeCredential(_geminiKeyTarget, key.trim());

  @override
  Future<void> deleteGeminiApiKey() async => _deleteCredential(_geminiKeyTarget);

  @override
  Future<String?> getSpotifyAccessToken() async =>
      _readCredential(_spotifyTokenTarget);

  @override
  Future<void> setSpotifyAccessToken(String token) async =>
      _writeCredential(_spotifyTokenTarget, token.trim());

  @override
  Future<void> deleteSpotifyAccessToken() async {
    _deleteCredential(_spotifyTokenTarget);
    _deleteCredential(_spotifyRefreshTarget);
    // Preserve spotify_client_id so users enter it only once.
  }

  @override
  Future<String?> getSpotifyRefreshToken() async =>
      _readCredential(_spotifyRefreshTarget);

  @override
  Future<void> setSpotifyRefreshToken(String token) async =>
      _writeCredential(_spotifyRefreshTarget, token.trim());

  @override
  Future<String?> getSpotifyClientId() async =>
      _readCredential(_spotifyClientIdTarget);

  @override
  Future<void> setSpotifyClientId(String clientId) async =>
      _writeCredential(_spotifyClientIdTarget, clientId.trim());

  @override
  Future<String> getOrCreateDatabaseKey() async {
    final existing = _readCredential(_dbKeyTarget);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    _writeCredential(_dbKeyTarget, hex);
    return hex;
  }
}

class InMemorySecureStorageService implements SecureStorageService {
  String? _geminiKey;
  String? _spotifyToken;
  String? _spotifyRefreshToken;
  String? _spotifyClientId;
  final String _dbKey = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  @override
  Future<String?> getSpotifyAccessToken() async => _spotifyToken;

  @override
  Future<void> setSpotifyAccessToken(String token) async =>
      _spotifyToken = token.trim();

  @override
  Future<void> deleteSpotifyAccessToken() async {
    _spotifyToken = null;
    _spotifyRefreshToken = null;
    // Preserve _spotifyClientId so users enter it only once.
  }

  @override
  Future<String?> getSpotifyRefreshToken() async => _spotifyRefreshToken;

  @override
  Future<void> setSpotifyRefreshToken(String token) async =>
      _spotifyRefreshToken = token.trim();

  @override
  Future<String?> getSpotifyClientId() async => _spotifyClientId;

  @override
  Future<void> setSpotifyClientId(String clientId) async =>
      _spotifyClientId = clientId.trim();

  @override
  Future<String?> getGeminiApiKey() async => _geminiKey;

  @override
  Future<void> setGeminiApiKey(String key) async => _geminiKey = key.trim();

  @override
  Future<void> deleteGeminiApiKey() async => _geminiKey = null;

  @override
  Future<String> getOrCreateDatabaseKey() async => _dbKey;
}
