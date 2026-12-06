/// Spellings of the wake word "Evox" that phone speech recognizers produce (English + Bangla).
const wakeSpellings = <String>[
  'evox', 'evoks', 'evocs', 'evoxx', 'eevox', 'ivox', 'ivoks', 'ebox', 'evax',
  'এভক্স', 'এভক্ষ', 'এভোক্স', 'ইভক্স', 'ইভক্ষ', 'ইভোক্স', 'ইভোক্ষ', 'ইভক্সি', 'ইভকস', 'এভকস', 'ইভক্',
];

/// True when [heard] (a phrase from the phone's speech recognizer) contains the wake word.
bool heardWakeWord(String heard) {
  final text = heard.toLowerCase().replaceAll(RegExp(r'[\s\-_.,!?।]'), '');
  if (text.isEmpty) return false;
  for (final w in wakeSpellings) {
    if (text.contains(w)) return true;
  }
  return false;
}

final _lead = RegExp(r'^[\s,.!?।\-]*');

String _cutOne(String text) {
  final lower = text.toLowerCase();
  // Optional greeting before the wake word: "hey evox", "ওকে ইভক্স".
  for (final greet in const ['hey', 'okay', 'ok', 'হেই', 'হে', 'ওকে']) {
    if (lower.startsWith(greet)) {
      final rest = text.substring(greet.length).replaceFirst(_lead, '');
      final restLower = rest.toLowerCase();
      for (final w in _bySize) {
        if (restLower.startsWith(w)) return rest.substring(w.length).replaceFirst(_lead, '');
      }
    }
  }
  // "e vox" / "e-vox" written with a gap.
  final gap = RegExp(r'^e[\s\-]vox', caseSensitive: false).firstMatch(text);
  if (gap != null) return text.substring(gap.end).replaceFirst(_lead, '');
  for (final w in _bySize) {
    if (lower.startsWith(w)) return text.substring(w.length).replaceFirst(_lead, '');
  }
  return text;
}

final _bySize = (List<String>.of(wakeSpellings)..sort((a, b) => b.length.compareTo(a.length)));

/// Removes the wake word (and "hey"/"ok" before it) from the START of a command, so
/// "Evox, call Rabin" becomes "call Rabin". Nothing else is changed.
String stripWakeWord(String text) {
  var current = text.replaceFirst(_lead, '');
  for (var i = 0; i < 3; i++) {
    final next = _cutOne(current);
    if (next == current) break;
    current = next;
  }
  return current.trim();
}

/// True when a short command only means "that is all": the conversation can end.
bool isStopPhrase(String text) {
  final t = text.toLowerCase().replaceAll(RegExp(r'[,.!?।]'), ' ').trim();
  if (t.isEmpty || t.length > 30) return false;
  const stops = [
    'ধন্যবাদ', 'থামো', 'থাক', 'থ্যাংক', 'ব্যস', 'আর কিছু না', 'শেষ',
    'stop', 'thanks', 'thank you', 'bye', "that's all", 'that is all',
  ];
  return stops.any(t.contains);
}
