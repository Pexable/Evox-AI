import '../../../core/network/api_client.dart';
import '../domain/memory_models.dart';
import '../domain/memory_repository.dart';

class MemoryRepositoryImpl implements MemoryRepository {
  MemoryRepositoryImpl(this._api);

  // The ApiClient base address already ends with /api/v1, so paths start here.
  final ApiClient _api;

  @override
  Future<List<MemoryItem>> list() async {
    final rows = await _api.getList('/memories');
    return rows
        .map((e) => MemoryItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> add({
    required String category,
    required String title,
    required String content,
  }) async {
    await _api.post(
      '/memories',
      data: {'category': category, 'title': title, 'content': content},
    );
  }

  @override
  Future<void> update(
    int id, {
    String? category,
    String? title,
    String? content,
    bool? isConfirmed,
  }) async {
    await _api.patch(
      '/memories/$id',
      data: {
        if (category != null) 'category': category,
        if (title != null) 'title': title,
        if (content != null) 'content': content,
        if (isConfirmed != null) 'is_confirmed': isConfirmed,
      },
    );
  }

  @override
  Future<void> delete(int id) => _api.delete('/memories/$id');

  @override
  Future<void> deleteAll() => _api.delete('/memories');

  @override
  Future<bool> learningEnabled() async {
    final json = await _api.get('/memories/settings/learning');
    return (json['enabled'] as bool?) ?? true;
  }

  @override
  Future<void> setLearningEnabled(bool enabled) async {
    await _api.patch('/memories/settings/learning', data: {'enabled': enabled});
  }
}
