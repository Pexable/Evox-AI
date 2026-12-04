/// Turns a chat answer into text that sounds natural when read aloud:
/// no markdown symbols, no web addresses, no action tags.
String speechText(String raw, {int maxChars = 3500}) {
  var t = raw;
  t = t.replaceAll(RegExp(r'\[\[action:[^\]]*\]\]'), ' ');
  t = t.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
  t = t.replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m.group(1)!);
  t = t.replaceAll(RegExp(r'https?://\S+'), ' ');
  t = t.replaceAll(RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true), '');
  t = t.replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '');
  t = t.replaceAll(RegExp(r'[*_`~#>|]'), '');
  t = t.replaceAll(RegExp(r'[ \t]+'), ' ');
  t = t.replaceAll(RegExp(r'\n{2,}'), '\n').trim();
  if (t.length > maxChars) {
    final cut = t.substring(0, maxChars);
    final end = cut.lastIndexOf(RegExp(r'[.।!?\n]'));
    t = end > maxChars ~/ 2 ? cut.substring(0, end + 1) : cut;
  }
  return t;
}

/// True when the text contains Bangla letters.
bool hasBangla(String text) => RegExp(r'[ঀ-৿]').hasMatch(text);
