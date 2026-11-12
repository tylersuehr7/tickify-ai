/// A unified diff of [a] → [b] (line-based, LCS), labelled with [path]; empty when equal.
String unifiedDiff(String path, String? a, String? b, {int context = 2}) {
  if (a == b) return '';
  final x = a == null ? <String>[] : a.split('\n'), y = b == null ? <String>[] : b.split('\n');
  final n = x.length, m = y.length;
  final lcs = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      lcs[i][j] = x[i] == y[j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] >= lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final ops = <(String, String)>[];
  var i = 0, j = 0;
  while (i < n || j < m) {
    if (i < n && j < m && x[i] == y[j]) {
      ops.add((' ', x[i++]));
      j++;
    } else if (j < m && (i == n || lcs[i][j + 1] >= lcs[i + 1][j])) {
      ops.add(('+', y[j++]));
    } else {
      ops.add(('-', x[i++]));
    }
  }
  final out = StringBuffer('--- ${a == null ? '/dev/null' : 'a/$path'}\n+++ ${b == null ? '/dev/null' : 'b/$path'}\n');
  var k = 0;
  while (k < ops.length) {
    if (ops[k].$1 == ' ') {
      k++;
      continue;
    }
    final start = (k - context).clamp(0, ops.length);
    var end = k;
    while (end < ops.length) {
      final nextChange = ops.indexWhere((o) => o.$1 != ' ', end);
      if (nextChange == -1 || nextChange - end > context * 2) break;
      end = nextChange + 1;
    }
    end = (end + context).clamp(0, ops.length);
    out.writeln('@@');
    for (final (op, line) in ops.sublist(start, end)) {
      out.writeln('$op$line');
    }
    k = end;
  }
  return out.toString();
}
