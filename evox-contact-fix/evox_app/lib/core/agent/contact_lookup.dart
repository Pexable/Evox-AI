/// How a contact search ended. Every outcome has its own honest Bangla message,
/// so the chat can never claim a call that was not prepared.
enum ContactStatus { foundOne, foundMultiple, notFound, permissionDenied, error }

class ContactLookup {
  const ContactLookup(
    this.status,
    this.query, {
    this.names = const [],
    this.byNumber = false,
  });

  final ContactStatus status;

  /// What was searched (the first spelling, or the number).
  final String query;

  /// Names of the matched contacts. Never phone numbers.
  final List<String> names;
  final bool byNumber;

  /// The value the server understands (`POST /tools/contact-result`).
  String get apiStatus {
    switch (status) {
      case ContactStatus.foundOne:
        return 'found_one';
      case ContactStatus.foundMultiple:
        return 'found_multiple';
      case ContactStatus.notFound:
        return 'not_found';
      case ContactStatus.permissionDenied:
        return 'permission_denied';
      case ContactStatus.error:
        return 'error';
    }
  }

  /// The message shown in the chat. Fixed text: nothing here depends on the AI.
  String get message {
    switch (status) {
      case ContactStatus.foundOne:
        return '${names.first}-কে পেয়েছি। নিচে নিশ্চিত করলে কল হবে।';
      case ContactStatus.foundMultiple:
        return '${names.length}জনকে পেয়েছি। নিচ থেকে একজনকে বেছে নিশ্চিত করুন।';
      case ContactStatus.notFound:
        final what = byNumber ? 'নম্বরে' : 'নামে';
        return '"$query" $what কন্টাক্ট লিস্টে কাউকে পাওয়া যায়নি। কোনো কল শুরু করা হয়নি।';
      case ContactStatus.permissionDenied:
        return 'কন্টাক্ট দেখার অনুমতি দরকার। ফোনের Settings → Apps → EVOX AI → Permissions → Contacts চালু করুন। কোনো কল শুরু করা হয়নি।';
      case ContactStatus.error:
        return 'কন্টাক্ট পড়া যায়নি। কোনো কল শুরু করা হয়নি।';
    }
  }
}
