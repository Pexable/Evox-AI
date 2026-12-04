import 'memory_models.dart';

abstract class MemoryRepository {
  /// Everything saved and everything waiting for review, newest first.
  Future<List<MemoryItem>> list();

  Future<void> add({
    required String category,
    required String title,
    required String content,
  });

  /// Only the given fields change. Editing text also confirms the item.
  Future<void> update(
    int id, {
    String? category,
    String? title,
    String? content,
    bool? isConfirmed,
  });

  Future<void> delete(int id);

  Future<void> deleteAll();

  /// Whether EVOX may learn new things from the user's chats.
  Future<bool> learningEnabled();

  Future<void> setLearningEnabled(bool enabled);
}
