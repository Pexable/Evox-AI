/// A contact from the phone book (name + all its numbers).
class ContactEntry {
  const ContactEntry(this.name, this.numbers);

  final String name;
  final List<String> numbers;
}

/// One person + one number the user can choose to call.
class CallOption {
  const CallOption(this.name, this.number);

  final String name;
  final String number;
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[.​‌‍]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String cleanNumber(String raw) => raw.replaceAll(RegExp(r'[^0-9+]'), '');

/// Finds contacts for a spoken/typed name.
///
/// [query] may hold several spellings separated by "/", "|" or ",", e.g.
/// "Rabin / রবিন", because a contact can be saved in Bangla or English.
/// An exact name match wins over partial matches.
List<CallOption> matchContacts(
  List<ContactEntry> all,
  String query, {
  int max = 5,
}) {
  final variants = query
      .split(RegExp(r'[/|,]'))
      .map(_norm)
      .where((v) => v.isNotEmpty)
      .toList();
  if (variants.isEmpty) return const [];

  final scored = <(int, ContactEntry)>[];
  for (final contact in all) {
    final name = _norm(contact.name);
    if (name.isEmpty) continue;
    var best = 0;
    for (final v in variants) {
      int score = 0;
      if (name == v) {
        score = 3;
      } else if (name.split(' ').contains(v) || name.startsWith(v)) {
        score = 2;
      } else if (name.contains(v) || (name.length >= 3 && v.contains(name))) {
        score = 1;
      }
      if (score > best) best = score;
    }
    if (best > 0) scored.add((best, contact));
  }
  if (scored.isEmpty) return const [];

  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.name.compareTo(b.$2.name);
  });
  final top = scored.first.$1;
  final chosen = top == 3 ? scored.where((e) => e.$1 == 3) : scored;

  final options = <CallOption>[];
  final seen = <String>{};
  for (final entry in chosen) {
    for (final raw in entry.$2.numbers) {
      final number = cleanNumber(raw);
      if (number.isEmpty || !seen.add(number)) continue;
      options.add(CallOption(entry.$2.name, number));
      if (options.length >= max) return options;
    }
  }
  return options;
}
