import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class SecureStorageService {
  Future<String?> getGeminiApiKey();
  Future<void> setGeminiApiKey(String key);
  Future<void> deleteGeminiApiKey();
  Future<String> getOrCreateDatabaseKey();
}

class WindowsSecureStorageService implements SecureStorageService {
  static const _geminiKeyName = 'orbit_gemini_api_key';
  static const _dbKeyName = 'orbit_sqlite_cipher_key';

  final FlutterSecureStorage _storage;

  WindowsSecureStorageService([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  @override
  Future<String?> getGeminiApiKey() => _storage.read(key: _geminiKeyName);

  @override
  Future<void> setGeminiApiKey(String key) =>
      _storage.write(key: _geminiKeyName, value: key.trim());

  @override
  Future<void> deleteGeminiApiKey() => _storage.delete(key: _geminiKeyName);

  @override
  Future<String> getOrCreateDatabaseKey() async {
    final existing = await _storage.read(key: _dbKeyName);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    final rng = Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _storage.write(key: _dbKeyName, value: hex);
    return hex;
  }
}

class InMemorySecureStorageService implements SecureStorageService {
  String? _geminiKey;
  String _dbKey = '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

  @override
  Future<String?> getGeminiApiKey() async => _geminiKey;

  @override
  Future<void> setGeminiApiKey(String key) async => _geminiKey = key.trim();

  @override
  Future<void> deleteGeminiApiKey() async => _geminiKey = null;

  @override
  Future<String> getOrCreateDatabaseKey() async => _dbKey;
}
