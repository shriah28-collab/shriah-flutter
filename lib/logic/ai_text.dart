// AI answers as plain text with **bold** parts (tested in test/ai_test.dart).
/// Splits one line into (text, bold) pieces. A lonely ** stays as it is.
List<(String, bool)> boldParts(String line) {
  final out = <(String, bool)>[];
  var at = 0;
  for (final m in RegExp(r'\*\*(.+?)\*\*').allMatches(line)) {
    if (m.start > at) out.add((line.substring(at, m.start), false));
    out.add((m[1]!, true));
    at = m.end;
  }
  if (at < line.length) out.add((line.substring(at), false));
  return out;
}

/// Newest first, no doubles, at most [max].
List<String> withRecent(List<String> old, String q, {int max = 30}) => [q, ...old.where((x) => x.toLowerCase() != q.toLowerCase())].take(max).toList();
