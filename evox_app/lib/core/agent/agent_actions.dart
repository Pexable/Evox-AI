import 'package:url_launcher/url_launcher.dart';

/// One phone action the AI asked for, e.g. tool=youtube_search arg="গান".
class AgentAction {
  const AgentAction(this.tool, this.arg);

  final String tool;
  final String arg;
}

class ParsedReply {
  const ParsedReply(this.text, this.actions);

  final String text;
  final List<AgentAction> actions;
}

/// Reads action tags like [[action:youtube_search|query]] from the AI reply
/// and runs them on the phone. Every action only opens an app or a screen,
/// so the user stays in control (a call only opens the dialer).
class AgentActions {
  static final RegExp _tag = RegExp(r'\[\[action:([a-z0-9_]+)\|([^\]]*)\]\]');

  static ParsedReply parse(String raw) {
    final actions = <AgentAction>[];
    for (final m in _tag.allMatches(raw)) {
      actions.add(AgentAction(m.group(1) ?? '', (m.group(2) ?? '').trim()));
    }
    final text = raw.replaceAll(_tag, '').trim();
    return ParsedReply(text, actions);
  }

  /// Tools that start a call flow. The app writes the message for these itself,
  /// after it has really searched the contacts.
  static bool isCallTool(String tool) => tool == 'call_contact' || tool == 'call';

  /// The reply without the action tags (what the user should read).
  static String strip(String raw) => parse(raw).text;

  /// Returns true when the phone accepted the action.
  static Future<bool> run(AgentAction action) async {
    final uri = toUri(action);
    if (uri == null) return false;
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// The link for simple tools (search, maps, open_url). Null = not supported.
  static Uri? toUri(AgentAction action) {
    final arg = action.arg;
    if (arg.isEmpty) return null;
    switch (action.tool) {
      case 'youtube_search':
        return Uri.https('www.youtube.com', '/results', {'search_query': arg});
      case 'web_search':
        return Uri.https('www.google.com', '/search', {'q': arg});
      case 'maps':
        return Uri.https(
          'www.google.com',
          '/maps/search/',
          {'api': '1', 'query': arg},
        );
      case 'call':
        {
          final digits = arg.replaceAll(RegExp(r'[^0-9+]'), '');
          if (digits.isEmpty) return null;
          return Uri(scheme: 'tel', path: digits);
        }
      case 'open_url':
        {
          final uri = Uri.tryParse(arg);
          if (uri == null) return null;
          if (uri.scheme != 'http' && uri.scheme != 'https') return null;
          return uri;
        }
      default:
        return null;
    }
  }
}
