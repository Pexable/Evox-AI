import '../../../core/network/api_client.dart';
import '../domain/account_models.dart';
import '../domain/account_repository.dart';

class AccountRepositoryImpl implements AccountRepository {
  AccountRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<MeInfo> me() async => MeInfo.fromJson(await _api.get('/me'));

  @override
  Future<UsageInfo> pingAgent() async {
    final json = await _api.post('/agent/ping');
    return UsageInfo.fromJson(json['usage'] as Map<String, dynamic>);
  }
}
