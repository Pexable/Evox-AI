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

String cleanNumber(String raw) => raw.replaceAll(RegExp(r'[^0-9+]'), '');

// ---------------------------------------------------------------------------
// Name matching that understands spelling differences and Bangla/English.
//
// Idea: write every name in Latin letters by sound ("মারিয়া" -> "mariya"),
// fold similar sounds together ("y"~"i", "o"~"u", "sh"~"s", doubled letters),
// then compare. "Maria", "Mariya" and "মারিয়া" all end up as "maria".
// Words like আপু / ভাই / apu / bhai are ignored when other words remain.
// ---------------------------------------------------------------------------

const _consonants = <String, String>{
  '\u0995': 'k',
  '\u0996': 'kh',
  '\u0997': 'g',
  '\u0998': 'gh',
  '\u0999': 'ng',
  '\u099a': 'ch',
  '\u099b': 'chh',
  '\u099c': 'j',
  '\u099d': 'jh',
  '\u099e': 'n',
  '\u099f': 't',
  '\u09a0': 'th',
  '\u09a1': 'd',
  '\u09a2': 'dh',
  '\u09a3': 'n',
  '\u09a4': 't',
  '\u09a5': 'th',
  '\u09a6': 'd',
  '\u09a7': 'dh',
  '\u09a8': 'n',
  '\u09aa': 'p',
  '\u09ab': 'f',
  '\u09ac': 'b',
  '\u09ad': 'bh',
  '\u09ae': 'm',
  '\u09af': 'j',
  '\u09b0': 'r',
  '\u09b2': 'l',
  '\u09b6': 'sh',
  '\u09b7': 'sh',
  '\u09b8': 's',
  '\u09b9': 'h',
  '\u09dc': 'r',
  '\u09dd': 'r',
  '\u09df': 'y',
  '\u09ce': 't',
  '\u0982': 'ng',
  '\u0983': 'h',
};

const _vowels = <String, String>{
  '\u0985': 'o',
  '\u0986': 'a',
  '\u0987': 'i',
  '\u0988': 'i',
  '\u0989': 'u',
  '\u098a': 'u',
  '\u098b': 'ri',
  '\u098f': 'e',
  '\u0990': 'oi',
  '\u0993': 'o',
  '\u0994': 'ou',
  '\u09be': 'a',
  '\u09bf': 'i',
  '\u09c0': 'i',
  '\u09c1': 'u',
  '\u09c2': 'u',
  '\u09c3': 'ri',
  '\u09c7': 'e',
  '\u09c8': 'oi',
  '\u09cb': 'o',
  '\u09cc': 'ou',
};

const _ignored = <String>{'\u09cd', '\u0981', '\u200d', '\u09bc', '\u200b', '\u200c'};

const _honorifics = <String>{'apa', 'api', 'apu', 'bhai', 'bhaiya', 'bhaiyya', 'doctor', 'dr', 'madam', 'mam', 'miss', 'mr', 'mrs', 'ms', 'sir', 'vai', 'vaiya', '\u0986\u09aa\u09be', '\u0986\u09aa\u09bf', '\u0986\u09aa\u09c1', '\u0986\u09aa\u09c1\u09b0', '\u09a1\u09be\u0995\u09cd\u09a4\u09be\u09b0', '\u09ad\u09be\u0987', '\u09ad\u09be\u0987\u099c\u09be\u09a8', '\u09ad\u09be\u0987\u09af\u09bc\u09be', '\u09ad\u09be\u0987\u09af\u09bc\u09c7\u09b0', '\u09ad\u09be\u0987\u09b0', '\u09ae\u09cd\u09af\u09be\u09a1\u09be\u09ae', '\u09b8\u09cd\u09af\u09be\u09b0'};

/// Bangla letters sometimes arrive as base letter + nukta; make them one letter.
String _joinNukta(String s) => s
    .replaceAll('\u09a1\u09bc', '\u09dc')
    .replaceAll('\u09a2\u09bc', '\u09dd')
    .replaceAll('\u09af\u09bc', '\u09df');

String _roman(String input) {
  final out = StringBuffer();
  for (final rune in _joinNukta(input).runes) {
    final c = String.fromCharCode(rune);
    if (_ignored.contains(c)) continue;
    final mapped = _consonants[c] ?? _vowels[c];
    if (mapped != null) {
      out.write(mapped);
    } else if (rune < 128) {
      out.write(c.toLowerCase());
    }
  }
  return out.toString();
}

String _fold(String roman) {
  var r = roman.toLowerCase();
  const pairs = <List<String>>[
    ['oi', 'i'],
    ['ou', 'u'],
    ['ph', 'f'],
    ['kh', 'k'],
    ['gh', 'g'],
    ['chh', 'c'],
    ['ch', 'c'],
    ['jh', 'j'],
    ['th', 't'],
    ['dh', 'd'],
    ['bh', 'b'],
    ['sh', 's'],
  ];
  for (final p in pairs) {
    r = r.replaceAll(p[0], p[1]);
  }
  r = r
      .replaceAll('z', 'j')
      .replaceAll('w', 'v')
      .replaceAll('q', 'k')
      .replaceAll('x', 'ks')
      .replaceAll('e', 'i')
      .replaceAll('y', 'i')
      .replaceAll('o', 'u')
      .replaceAll('h', '');
  return r.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m.group(1)!);
}

String _skeleton(String folded) => folded.replaceAll(RegExp(r'[aiu]'), '');

int _distance(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = prev[j] + 1;
      if (cur[j - 1] + 1 < best) best = cur[j - 1] + 1;
      if (prev[j - 1] + cost < best) best = prev[j - 1] + cost;
      cur[j] = best;
    }
    prev = cur;
  }
  return prev[b.length];
}

/// How alike two single words sound, 0..1.
double _wordSimilarity(String a, String b) {
  if (a == b) return 1.0;
  final ra = _roman(a);
  final rb = _roman(b);
  if (ra == rb) return 0.97;
  final fa = _fold(ra);
  final fb = _fold(rb);
  if (fa == fb) return 0.92;
  final longest = fa.length > fb.length ? fa.length : fb.length;
  if (longest == 0) return 0.0;
  var best = 1 - _distance(fa, fb) / longest;
  final sameSkeleton =
      _skeleton(fa).length >= 2 && _skeleton(fa) == _skeleton(fb);
  if (sameSkeleton) {
    // Only vowels differ ("Robin" / "Rabin"): a spelling variant.
    if (best < 0.8) best = 0.8;
  } else if (best < 0.85) {
    // A different consonant ("Rabbi" / "Rabin") is a different name.
    best = best * 0.8;
  }
  final short = a.length <= b.length ? a : b;
  final long = a.length <= b.length ? b : a;
  if (short.length >= 3 && long.startsWith(short) && best < 0.85) best = 0.85;
  // A name inside a longer word ("rabin" in "snkrabin"): partial match.
  final shorter = fa.length <= fb.length ? fa : fb;
  final longer = fa.length <= fb.length ? fb : fa;
  if (shorter.length >= 5 && longer.contains(shorter) && best < 0.82) {
    best = 0.82;
  }
  return best;
}

/// The words of a name, lower-case, without punctuation and without
/// words like "ভাই" / "apu" (unless nothing else is left).
List<String> nameWords(String name) {
  final cleaned = name
      .toLowerCase()
      .replaceAll(RegExp('[.\u200b\u200c\u200d\'\u2019]'), '')
      .replaceAll(RegExp(r'[-_()]+'), ' ');
  final all = cleaned.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final kept = all.where((w) => !_honorifics.contains(w)).toList();
  return kept.isEmpty ? all : kept;
}

/// True when both names are the same person-name apart from honorific words.
bool sameName(String a, String b) =>
    nameWords(a).join(' ') == nameWords(b).join(' ');

double _nameScore(List<String> query, List<String> contact) {
  if (query.isEmpty || contact.isEmpty) return 0.0;
  if (query.join(' ') == contact.join(' ')) return 1.0;
  var total = 0.0;
  for (final q in query) {
    var best = 0.0;
    for (final c in contact) {
      final s = _wordSimilarity(q, c);
      if (s > best) best = s;
    }
    total += best;
  }
  final match = total / query.length;
  if (match < 0.75) return 0.0;
  // Extra words in the contact ("Snk Rabin Hq 2sig") lower the score only a little,
  // so a name inside a longer contact name is still found.
  final coverage = query.length >= contact.length ? 1.0 : query.length / contact.length;
  return match * (0.75 + 0.25 * coverage);
}

/// Finds contacts for a spoken/typed name, best match first.
///
/// [query] may hold several spellings separated by "/", "|" or ",", e.g.
/// "Rabin / রবিন". An exact name (ignoring ভাই/আপু) wins alone; otherwise the
/// closest-sounding names are returned.
List<CallOption> matchContacts(
  List<ContactEntry> all,
  String query, {
  int max = 5,
}) {
  final variants = query
      .split(RegExp(r'[/|,]'))
      .map(nameWords)
      .where((v) => v.isNotEmpty)
      .toList();
  if (variants.isEmpty) return const [];

  final scored = <(double, ContactEntry)>[];
  for (final contact in all) {
    final words = nameWords(contact.name);
    var best = 0.0;
    for (final v in variants) {
      final s = _nameScore(v, words);
      if (s > best) best = s;
    }
    if (best > 0) scored.add((best, contact));
  }
  if (scored.isEmpty) return const [];

  scored.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : a.$2.name.compareTo(b.$2.name);
  });
  final top = scored.first.$1;
  final floor = top >= 1.0 ? 1.0 : (top - 0.12 > 0.55 ? top - 0.12 : 0.55);
  final chosen = scored.where((e) => e.$1 >= floor);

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

/// True for text like "+880 1711-111111": no letters and at least 5 digits.
bool looksLikeNumber(String text) {
  final t = text.trim();
  if (t.isEmpty) return false;
  if (RegExp(r'[A-Za-z\u0980-\u09FF]').hasMatch(t)) return false;
  return RegExp(r'[0-9]').allMatches(t).length >= 5;
}

String _tail10(String raw) {
  final d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  return d.length > 10 ? d.substring(d.length - 10) : d;
}

/// Finds contacts by phone number. "01711-111111" and "+8801711111111" are the same
/// number (the last 10 digits are compared). A short number (5-9 digits) matches
/// numbers that end with it.
List<CallOption> findContactsByNumber(
  List<ContactEntry> all,
  String number, {
  int max = 5,
}) {
  final wanted = _tail10(number);
  if (wanted.length < 5) return const [];
  final options = <CallOption>[];
  final seen = <String>{};
  for (final contact in all) {
    for (final raw in contact.numbers) {
      final n = cleanNumber(raw);
      if (n.isEmpty) continue;
      final tail = _tail10(n);
      final match = wanted.length >= 10 ? tail == wanted : tail.endsWith(wanted);
      if (match && seen.add(n)) {
        options.add(CallOption(contact.name, n));
        if (options.length >= max) return options;
      }
    }
  }
  return options;
}
