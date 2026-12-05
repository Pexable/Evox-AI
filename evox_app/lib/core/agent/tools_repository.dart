import '../network/api_client.dart';
import 'contact_lookup.dart';

class VideoResult {
  const VideoResult(this.videoId, this.title);

  final String videoId;
  final String title;
}

/// Server helpers used while carrying out an AI action.
abstract class ToolsRepository {
  /// Finds the best matching YouTube video. Throws AppException
  /// (`youtube_not_configured`, `video_not_found`, ...).
  Future<VideoResult> youtubeVideo(String query);

  /// Tells the server what the phone found in the contacts (names only, never
  /// numbers), so the chat history holds the truth. Failures are not important.
  Future<void> reportContactResult({
    required int conversationId,
    required ContactLookup lookup,
  });
}

class ToolsRepositoryImpl implements ToolsRepository {
  ToolsRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<VideoResult> youtubeVideo(String query) async {
    final json = await _api.post('/tools/youtube-search', data: {'query': query});
    return VideoResult(
      json['video_id'] as String,
      (json['title'] as String?) ?? '',
    );
  }

  @override
  Future<void> reportContactResult({
    required int conversationId,
    required ContactLookup lookup,
  }) async {
    await _api.post(
      '/tools/contact-result',
      data: {
        'conversation_id': conversationId,
        'query': lookup.query,
        'names': lookup.names,
        'status': lookup.apiStatus,
        'by_number': lookup.byNumber,
      },
    );
  }
}
