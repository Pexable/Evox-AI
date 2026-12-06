import '../error/app_exception.dart';
import 'agent_actions.dart';
import 'contact_lookup.dart';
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
  const ActionOutcome({
    this.note,
    this.pending,
    this.lookup,
    this.message,
    this.operateGoal,
  });

  /// A short message for the user (what went wrong, or what was opened).
  final String? note;
  final PendingCall? pending;

  /// For contact searches: how the search ended.
  final ContactLookup? lookup;

  /// For call actions: the chat message (fixed text, written after the real search).
  final String? message;

  /// A task for EVOX Operator. It never starts by itself: the user must confirm first.
  final String? operateGoal;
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
      case 'operate':
        return action.arg.trim().isEmpty
            ? const ActionOutcome(note: 'কী করতে হবে বোঝা যায়নি।')
            : ActionOutcome(operateGoal: action.arg.trim());
      default:
        final uri = AgentActions.toUri(action) ?? await _customUri(action);
        if (uri == null) {
          return const ActionOutcome(note: 'এই কাজটা করা যায়নি।');
        }
        final ok = await opener.open(uri);
        return ActionOutcome(note: ok ? null : 'অ্যাপ বা লিংকটা খোলা যায়নি।');
    }
  }

  List<CustomTool>? _customTools;

  /// Extra tools installed by the owner (admin panel -> Tools). The list is fetched when a tag
  /// names a tool the app does not know, then kept; it is fetched again if the name is missing.
  Future<Uri?> _customUri(AgentAction action) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      if (_customTools == null || attempt == 1) {
        try {
          _customTools = await tools.customTools();
        } catch (_) {
          return null;
        }
      }
      for (final tool in _customTools!) {
        if (tool.name == action.tool) return tool.uriFor(action.arg);
      }
    }
    return null;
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
    final shown = query.split(RegExp(r'[/|,]')).first.trim();
    final byNumber = looksLikeNumber(query);
    final List<ContactEntry> all;
    try {
      all = await contacts.all();
    } on ContactsPermissionDenied {
      final lookup = ContactLookup(
        ContactStatus.permissionDenied,
        shown,
        byNumber: byNumber,
      );
      return ActionOutcome(
        note:
            'কন্টাক্ট দেখার অনুমতি দরকার। ফোনের Settings → Apps → EVOX AI → Permissions → Contacts চালু করুন।',
        lookup: lookup,
        message: lookup.message,
      );
    } catch (_) {
      final lookup =
          ContactLookup(ContactStatus.error, shown, byNumber: byNumber);
      return ActionOutcome(
        note: 'কন্টাক্ট পড়া যায়নি।',
        lookup: lookup,
        message: lookup.message,
      );
    }
    final options =
        byNumber ? findContactsByNumber(all, query) : matchContacts(all, query);
    if (options.isEmpty) {
      final lookup =
          ContactLookup(ContactStatus.notFound, shown, byNumber: byNumber);
      return ActionOutcome(
        note: '"$shown" ${byNumber ? 'নম্বরে' : 'নামে'} কোনো কন্টাক্ট পাইনি।',
        lookup: lookup,
        message: lookup.message,
      );
    }
    final names = <String>[];
    for (final o in options) {
      if (!names.contains(o.name)) names.add(o.name);
    }
    final lookup = ContactLookup(
      names.length == 1 ? ContactStatus.foundOne : ContactStatus.foundMultiple,
      shown,
      names: names,
      byNumber: byNumber,
    );
    return ActionOutcome(
      pending: PendingCall(query, options),
      lookup: lookup,
      message: lookup.message,
    );
  }

  ActionOutcome _callNumber(String raw) {
    final number = cleanNumber(raw);
    if (number.length < 3) {
      return const ActionOutcome(note: 'ফোন নম্বরটা বোঝা যায়নি।');
    }
    return ActionOutcome(
      pending: PendingCall(number, [CallOption(number, number)]),
      message: 'নিচে নিশ্চিত করলে এই নম্বরে কল হবে।',
    );
  }
}
