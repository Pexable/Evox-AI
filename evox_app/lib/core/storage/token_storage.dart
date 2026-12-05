import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps tokens in the Android Keystore-backed secure storage.
class TokenStorage {
  TokenStorage([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _serverKey = 'server_url';
  static const _wakeKey = 'picovoice_access_key';

  Future<String?> get accessToken => _storage.read(key: _accessKey);
  Future<String?> get refreshToken => _storage.read(key: _refreshKey);
  Future<String?> get serverUrl => _storage.read(key: _serverKey);

  /// The user's own Picovoice AccessKey (hands-free wake word). Never leaves the phone.
  Future<String?> get wakeAccessKey => _storage.read(key: _wakeKey);
  Future<void> saveWakeAccessKey(String key) =>
      _storage.write(key: _wakeKey, value: key);
  Future<void> clearWakeAccessKey() => _storage.delete(key: _wakeKey);

  Future<void> saveTokens(String access, String refresh) async {
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<void> clearTokens() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }

  Future<void> saveServerUrl(String url) =>
      _storage.write(key: _serverKey, value: url);
}
