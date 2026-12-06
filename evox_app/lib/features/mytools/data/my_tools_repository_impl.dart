import '../../../core/network/api_client.dart';
import '../../admin/domain/admin_models.dart';
import '../domain/my_tools_repository.dart';

class MyToolsRepositoryImpl implements MyToolsRepository {
  MyToolsRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<List<ToolPackageInfo>> tools() async {
    final rows = await _api.getList('/my-tools');
    return rows
        .map((e) => ToolPackageInfo.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> check(Map<String, dynamic> manifest) async {
    await _api.post('/my-tools/validate', data: {'manifest': manifest});
  }

  @override
  Future<MyToolInstall> install(Map<String, dynamic> manifest) async {
    final json = await _api.post('/my-tools', data: {'manifest': manifest});
    return MyToolInstall(
      json['outcome'] as String,
      ToolPackageInfo.fromJson(json['tool'] as Map<String, dynamic>),
    );
  }

  @override
  Future<ToolPackageInfo> setEnabled(String name, bool enabled) async {
    final json = await _api.patch(
      '/my-tools/${Uri.encodeComponent(name)}',
      data: {'enabled': enabled},
    );
    return ToolPackageInfo.fromJson(json);
  }

  @override
  Future<void> remove(String name) =>
      _api.delete('/my-tools/${Uri.encodeComponent(name)}');
}
