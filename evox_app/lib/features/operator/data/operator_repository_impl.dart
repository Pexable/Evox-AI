import '../../../core/network/api_client.dart';
import '../../../core/operator/screen_operator.dart';
import '../domain/operator_repository.dart';

class OperatorRepositoryImpl implements OperatorRepository {
  OperatorRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<OperatorPlan> step({
    required String goal,
    required int step,
    required ScreenSnapshot screen,
    required List<String> history,
  }) async {
    final json = await _api.post(
      '/operator/step',
      data: {
        'goal': goal,
        'step': step,
        'package': screen.package,
        'nodes': [for (final n in screen.nodes) n.toJson()],
        'history': history,
      },
    );
    return OperatorPlan.fromJson(json);
  }
}
