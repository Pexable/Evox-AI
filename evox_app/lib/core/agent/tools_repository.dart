import '../network/api_client.dart';
import 'contact_lookup.dart';

class VideoResult {
  const VideoResult(this.videoId, this.title);

  final String videoId;
  final String title;
}

/// An extra tool the owner installed that the PHONE carries out (opens a link).
/// Server-side tools never reach the phone: the server runs them itself.
class CustomTool {
  const CustomTool({
    required this.name,
    required this.template,
    this.maxLength = 200,
  });

  final String name;

  /// A full https link with `{input}` once, e.g. `https://example.com/?q={input}`.
  final String template;
  final int maxLength;

  /// The link to open for [input], or null when it is not safe.
  /// The host always comes from the template, never from the AI's text.
  Uri? uriFor(String input) {
    final text = input.replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ').trim();
    if (text.isEmpty || !template.contains('{input}')) return null;
    final cut = text.length > maxLength ? text.substring(0, maxLength) : text;
    final uri = Uri.tryParse(template.replaceFirst('{input}', Uri.encodeComponent(cut)));
    final base = Uri.tryParse(template.replaceFirst('{input}', 'x'));
    if (uri == null || base == null) return null;
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.host != base.host) {
      return null;
    }
    return uri;
  }
}

/// Server helpers used while carrying out an AI action.
abstract class ToolsRepository {
  /// Finds the best matching YouTube video. Throws AppException
  /// (`youtube_not_configured`, `video_not_found`, ...).
  Future<VideoResult> youtubeVideo(String query);

  /// The extra link-opening tools the owner switched on (needs sign-in).
  Future<List<CustomTool>> customTools();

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
  Future<List<CustomTool>> customTools() async {
    final json = await _api.get('/tools/registry');
    final rows = json['tools'] as List<dynamic>? ?? <dynamic>[];
    final tools = <CustomTool>[];
    for (final row in rows) {
      final map = row as Map<String, dynamic>;
      final template = map['template'];
      if (map['kind'] == 'open_url' && template is String) {
        tools.add(
          CustomTool(
            name: map['name'] as String,
            template: template,
            maxLength: (map['max_length'] as int?) ?? 200,
          ),
        );
      }
    }
    return tools;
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
