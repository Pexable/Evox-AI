import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import '../domain/app_user.dart';
import '../domain/auth_repository.dart';

class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl(this._api, this._storage);

  final ApiClient _api;
  final TokenStorage _storage;

  @override
  Future<AppUser> login(String email, String password) async {
    final json = await _api.post(
      '/auth/login',
      data: {'email': email.trim(), 'password': password},
      auth: false,
    );
    return _saveSession(json);
  }

  @override
  Future<AppUser> register(String email, String password) async {
    final json = await _api.post(
      '/auth/register',
      data: {'email': email.trim(), 'password': password},
      auth: false,
    );
    return _saveSession(json);
  }

  @override
  Future<AppUser?> restoreSession() async {
    if (await _storage.accessToken == null &&
        await _storage.refreshToken == null) {
      return null;
    }
    try {
      final json = await _api.get('/me');
      return AppUser.fromJson(json['user'] as Map<String, dynamic>);
    } on AppException catch (e) {
      if (e.isAuthProblem) {
        await _storage.clearTokens();
        return null;
      }
      rethrow; // e.g. no network: keep the tokens and show the error
    }
  }

  @override
  Future<void> logout() async {
    final refresh = await _storage.refreshToken;
    if (refresh != null) {
      try {
        await _api.post('/auth/logout', data: {'refresh_token': refresh}, auth: false);
      } on AppException {
        // Best effort: tokens are removed locally anyway.
      }
    }
    await _storage.clearTokens();
  }

  Future<AppUser> _saveSession(Map<String, dynamic> json) async {
    await _storage.saveTokens(
      json['access_token'] as String,
      json['refresh_token'] as String,
    );
    return AppUser.fromJson(json['user'] as Map<String, dynamic>);
  }
}
