import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the refresh token lives between app starts. The access token is only kept in memory.
abstract class TokenStore {
  Future<String?> readRefreshToken();

  Future<void> saveRefreshToken(String token);

  Future<void> clear();
}

/// Android's encrypted storage (Keystore-backed), so another app or a backup cannot read it.
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'fifty30.refreshToken';
  final FlutterSecureStorage _storage;

  // Android can lose the key that encrypts this storage (a restored backup, a reset Keystore).
  // Then the saved token is unreadable: forget it and sign in again rather than fail to start.
  @override
  Future<String?> readRefreshToken() async {
    try {
      return await _storage.read(key: _key).timeout(const Duration(seconds: 5));
    } catch (_) {
      try {
        await _storage.deleteAll();
      } catch (_) {
        // Nothing more to clean.
      }
      return null;
    }
  }

  @override
  Future<void> saveRefreshToken(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// For tests.
class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.token]);

  String? token;

  @override
  Future<String?> readRefreshToken() async => token;

  @override
  Future<void> saveRefreshToken(String value) async => token = value;

  @override
  Future<void> clear() async => token = null;
}
