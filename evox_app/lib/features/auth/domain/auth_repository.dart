import 'app_user.dart';

abstract class AuthRepository {
  Future<AppUser> login(String email, String password);

  /// Works only for emails the owner has invited.
  Future<AppUser> register(String email, String password);

  /// Returns the signed-in user, or null when there is no valid session.
  Future<AppUser?> restoreSession();

  Future<void> logout();
}
