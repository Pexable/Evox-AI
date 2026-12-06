import '../../../core/network/api_client.dart';
import '../domain/feedback_repository.dart';

class FeedbackRepositoryImpl implements FeedbackRepository {
  FeedbackRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<FeedbackResult> rate(int messageId, int rating, {String? correction}) async {
    final json = await _api.post(
      '/feedback/messages/$messageId',
      data: {
        'rating': rating,
        if (correction != null && correction.trim().isNotEmpty)
          'correction': correction.trim(),
      },
    );
    return FeedbackResult.fromJson(json);
  }

  @override
  Future<Map<int, int>> ratings(int conversationId) async {
    final json = await _api.get('/feedback/conversations/$conversationId');
    final raw = (json['ratings'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    return {for (final e in raw.entries) int.parse(e.key): e.value as int};
  }
}
