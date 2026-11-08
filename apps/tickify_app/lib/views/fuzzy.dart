/// A fuzzy match score of [query] against [text] (higher is better), or null when it doesn't match. Each word of the
/// query must match on its own, in any order, its letters in order; prefixes, substrings, consecutive letters and
/// word starts score higher.
int? fuzzyScore(String query, String text) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return 0;
  final t = text.toLowerCase();
  var total = 0;
  for (final w in words) {
    final s = _word(w, t);
    if (s == null) return null;
    total += s;
  }
  if (words.length > 1 && t.contains(query.toLowerCase().trim())) total += 15;
  return total - t.length ~/ 12;
}

int? _word(String q, String t) {
  var score = 0, from = 0, prev = -2;
  for (var k = 0; k < q.length; k++) {
    final j = t.indexOf(q[k], from);
    if (j < 0) return null;
    if (j == prev + 1) score += 5;
    if (j == 0 || ' -_/.›·'.contains(t[j - 1])) score += 8;
    score -= (j - from).clamp(0, 10);
    prev = j;
    from = j + 1;
  }
  if (t.startsWith(q)) score += 25;
  final at = t.indexOf(q);
  if (at >= 0) score += at == 0 || ' -_/.›·'.contains(t[at - 1]) ? 20 : 10;
  return score;
}
