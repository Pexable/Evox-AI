import 'account_models.dart';

abstract class AccountRepository {
  Future<MeInfo> me();

  /// Costs one request. Proves that the server, login and quota all work.
  Future<UsageInfo> pingAgent();
}
