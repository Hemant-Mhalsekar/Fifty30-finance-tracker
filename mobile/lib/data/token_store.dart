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

  @override
  Future<String?> readRefreshToken() => _storage.read(key: _key);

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
