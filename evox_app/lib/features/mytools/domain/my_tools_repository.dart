import '../../admin/domain/admin_models.dart';

/// The result of adding a personal tool: `created`, `replaced` or `unchanged`.
class MyToolInstall {
  const MyToolInstall(this.outcome, this.tool);

  final String outcome;
  final ToolPackageInfo tool;
}

/// Tools a normal user adds for their OWN account (nobody else sees them).
abstract class MyToolsRepository {
  Future<List<ToolPackageInfo>> tools();

  /// Checks a tool file with the personal-tool rules, without saving it.
  /// Throws AppException with the server's message when it is not allowed.
  Future<void> check(Map<String, dynamic> manifest);

  Future<MyToolInstall> install(Map<String, dynamic> manifest);

  Future<ToolPackageInfo> setEnabled(String name, bool enabled);

  Future<void> remove(String name);
}
