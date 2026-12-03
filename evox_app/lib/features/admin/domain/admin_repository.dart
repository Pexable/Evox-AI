import 'admin_models.dart';

abstract class AdminRepository {
  Future<List<AdminUser>> users();

  /// Only the fields you pass are changed.
  Future<AdminUser> updateUser(
    int id, {
    String? status,
    int? dailyRequestLimit,
    int? dailyTokenLimit,
  });

  Future<void> resetUsage(int id);

  Future<List<AllowedEmail>> invites();
  Future<void> invite(String email, {String? note});

  /// If the person already has an account it is suspended by the server.
  Future<void> removeInvite(String email);

  Future<List<AuditEntry>> audit();
  Future<List<ProviderInfo>> providers();
}
