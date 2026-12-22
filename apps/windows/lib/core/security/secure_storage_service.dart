import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

abstract class SecureStorageService {
  Future<String?> getGeminiApiKey();
  Future<void> setGeminiApiKey(String key);
  Future<void> deleteGeminiApiKey();
  Future<String> getOrCreateDatabaseKey();
}

/// Stores secrets directly in Windows Credential Manager via Win32 Advapi32
/// (CredRead / CredWrite / CredDelete), avoiding C++ ATL dependencies.
class WindowsSecureStorageService implements SecureStorageService {
  static const _geminiKeyTarget = 'OrbitCompanion/gemini_api_key';
  static const _dbKeyTarget = 'OrbitCompanion/sqlite_cipher_key';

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
      CredWrite(cred, 0);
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
  final String _dbKey = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  @override
  Future<String?> getGeminiApiKey() async => _geminiKey;

  @override
  Future<void> setGeminiApiKey(String key) async => _geminiKey = key.trim();

  @override
  Future<void> deleteGeminiApiKey() async => _geminiKey = null;

  @override
  Future<String> getOrCreateDatabaseKey() async => _dbKey;
}
