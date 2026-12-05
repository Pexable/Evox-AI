import '../../../core/network/api_client.dart';
import '../domain/admin_models.dart';
import '../domain/admin_repository.dart';

class AdminRepositoryImpl implements AdminRepository {
  AdminRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<List<AdminUser>> users() async {
    final rows = await _api.getList('/admin/users');
    return rows
        .map((e) => AdminUser.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<AdminUser> updateUser(
    int id, {
    String? status,
    int? dailyRequestLimit,
    int? dailyTokenLimit,
  }) async {
    final json = await _api.patch(
      '/admin/users/$id',
      data: {
        if (status != null) 'status': status,
        if (dailyRequestLimit != null) 'daily_request_limit': dailyRequestLimit,
        if (dailyTokenLimit != null) 'daily_token_limit': dailyTokenLimit,
      },
    );
    return AdminUser.fromJson(json);
  }

  @override
  Future<void> resetUsage(int id) async {
    await _api.post('/admin/users/$id/reset-usage');
  }

  @override
  Future<List<AllowedEmail>> invites() async {
    final rows = await _api.getList('/admin/allowed-emails');
    return rows
        .map((e) => AllowedEmail.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> invite(String email, {String? note}) async {
    await _api.post(
      '/admin/allowed-emails',
      data: {'email': email.trim(), if (note != null) 'note': note},
    );
  }

  @override
  Future<void> removeInvite(String email) =>
      _api.delete('/admin/allowed-emails/${Uri.encodeComponent(email)}');

  @override
  Future<List<AuditEntry>> audit() async {
    final rows = await _api.getList('/admin/audit?limit=100');
    return rows
        .map((e) => AuditEntry.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<ProviderInfo>> providers() async {
    final json = await _api.get('/admin/system');
    final rows = (json['providers'] as List<dynamic>? ?? <dynamic>[]);
    return rows
        .map((e) => ProviderInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<ToolPackageInfo>> tools() async {
    final rows = await _api.getList('/admin/tools');
    return rows
        .map((e) => ToolPackageInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> checkTool(Map<String, dynamic> manifest) async {
    await _api.post('/admin/tools/validate', data: {'manifest': manifest});
  }

  @override
  Future<ToolInstallResult> installTool(Map<String, dynamic> manifest) async {
    final json = await _api.post('/admin/tools', data: {'manifest': manifest});
    return ToolInstallResult(
      json['outcome'] as String,
      ToolPackageInfo.fromJson(json['tool'] as Map<String, dynamic>),
    );
  }

  @override
  Future<ToolPackageInfo> setToolEnabled(String name, bool enabled) async {
    final json = await _api.patch(
      '/admin/tools/${Uri.encodeComponent(name)}',
      data: {'enabled': enabled},
    );
    return ToolPackageInfo.fromJson(json);
  }

  @override
  Future<ToolPackageInfo> rollbackTool(String name, String version) async {
    final json = await _api.post(
      '/admin/tools/${Uri.encodeComponent(name)}/rollback',
      data: {'version': version},
    );
    return ToolPackageInfo.fromJson(json);
  }

  @override
  Future<void> deleteTool(String name) =>
      _api.delete('/admin/tools/${Uri.encodeComponent(name)}');
}
