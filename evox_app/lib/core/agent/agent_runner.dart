import '../error/app_exception.dart';
import 'agent_actions.dart';
import 'contact_match.dart';
import 'device_services.dart';
import 'tools_repository.dart';

/// A call waiting for the user's "yes". Nothing is dialed before that.
class PendingCall {
  const PendingCall(this.query, this.options);

  final String query;
  final List<CallOption> options;
}

/// What happened when an action was carried out.
class ActionOutcome {
  const ActionOutcome({this.note, this.pending});

  /// A short message for the user (what went wrong, or what was opened).
  final String? note;
  final PendingCall? pending;
}

/// Carries out the actions the AI asked for.
///
/// Safe by design:
/// - calls never start by themselves: they become a [PendingCall] and the user must confirm,
/// - only the fixed tools below exist, anything else is ignored.
class AgentRunner {
  AgentRunner({
    required this.opener,
    required this.contacts,
    required this.tools,
  });

  final UrlOpener opener;
  final ContactsService contacts;
  final ToolsRepository tools;

  Future<ActionOutcome> perform(AgentAction action) async {
    switch (action.tool) {
      case 'play_song':
        return _playSong(action.arg);
      case 'call_contact':
        return _callContact(action.arg);
      case 'call':
        return _callNumber(action.arg);
      default:
        final uri = AgentActions.toUri(action);
        if (uri == null) {
          return const ActionOutcome(note: 'এই কাজটা করা যায়নি।');
        }
        final ok = await opener.open(uri);
        return ActionOutcome(note: ok ? null : 'অ্যাপ বা লিংকটা খোলা যায়নি।');
    }
  }

  Future<ActionOutcome> _playSong(String query) async {
    if (query.isEmpty) return const ActionOutcome();
    final search = AgentActions.toUri(AgentAction('youtube_search', query));
    try {
      final video = await tools.youtubeVideo(query);
      // The YouTube app plays the exact video; the web link is the backup.
      var ok = await opener.open(Uri.parse('vnd.youtube:${video.videoId}'));
      if (!ok) {
        ok = await opener.open(
          Uri.https('www.youtube.com', '/watch', {'v': video.videoId}),
        );
      }
      return ActionOutcome(note: ok ? null : 'YouTube খোলা যায়নি।');
    } on AppException catch (e) {
      // Fall back to the search page so the user still gets somewhere.
      if (search != null) await opener.open(search);
      final reason = e.code == 'youtube_not_configured'
          ? 'সার্ভারে YouTube key নেই, তাই শুধু সার্চ পেজ খুলেছি।'
          : e.code == 'video_not_found'
              ? 'সঠিক ভিডিও পাইনি, সার্চ পেজ খুলেছি।'
              : '${e.message} সার্চ পেজ খুলেছি।';
      return ActionOutcome(note: reason);
    }
  }

  Future<ActionOutcome> _callContact(String query) async {
    if (query.isEmpty) return const ActionOutcome();
    final List<ContactEntry> all;
    try {
      all = await contacts.all();
    } on ContactsPermissionDenied {
      return const ActionOutcome(
        note:
            'কন্টাক্ট দেখার অনুমতি দরকার। ফোনের Settings → Apps → EVOX AI → Permissions → Contacts চালু করুন।',
      );
    } catch (_) {
      return const ActionOutcome(note: 'কন্টাক্ট পড়া যায়নি।');
    }
    final options = matchContacts(all, query);
    if (options.isEmpty) {
      final shown = query.split(RegExp(r'[/|,]')).first.trim();
      return ActionOutcome(note: '"$shown" নামে কোনো কন্টাক্ট পাইনি।');
    }
    return ActionOutcome(pending: PendingCall(query, options));
  }

  ActionOutcome _callNumber(String raw) {
    final number = cleanNumber(raw);
    if (number.length < 3) {
      return const ActionOutcome(note: 'ফোন নম্বরটা বোঝা যায়নি।');
    }
    return ActionOutcome(
      pending: PendingCall(number, [CallOption(number, number)]),
    );
  }
}
