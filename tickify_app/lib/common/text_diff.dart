/// Which lines differ between two texts: what a version comparison shows.
library;

/// What happened to a line: in both, only in the newer text, or only in the older one.
enum DiffOp {
  /// In both.
  same,

  /// Only in the newer text.
  added,

  /// Only in the older text.
  removed,
}

/// One line of a comparison.
typedef DiffLine = ({DiffOp op, String text});

/// The lines of [before] and [after] in order, each marked same, removed (only in [before]) or added (only in
/// [after]): a shortest edit script (Myers' algorithm), so unchanged lines line up as much as they can.
List<DiffLine> diffLines(String before, String after) {
  final a = before.split('\n'), b = after.split('\n');
  // Lines the same at both ends need no search.
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }
  final middle = _myers(a.sublist(start, endA), b.sublist(start, endB));
  return [
    for (final line in a.take(start)) (op: DiffOp.same, text: line),
    ...middle,
    for (final line in a.skip(endA)) (op: DiffOp.same, text: line),
  ];
}

List<DiffLine> _myers(List<String> a, List<String> b) {
  final n = a.length, m = b.length, max = n + m;
  if (n == 0) return [for (final l in b) (op: DiffOp.added, text: l)];
  if (m == 0) return [for (final l in a) (op: DiffOp.removed, text: l)];
  final v = <int, int>{1: 0};
  final trace = <Map<int, int>>[];
  for (var d = 0; d <= max; d++) {
    trace.add(Map.of(v));
    for (var k = -d; k <= d; k += 2) {
      final down = k == -d || (k != d && v[k - 1]! < v[k + 1]!);
      var x = down ? v[k + 1]! : v[k - 1]! + 1;
      var y = x - k;
      while (x < n && y < m && a[x] == b[y]) {
        x++;
        y++;
      }
      v[k] = x;
      if (x >= n && y >= m) return _walkBack(trace, a, b, d);
    }
  }
  return const []; // not reached
}

List<DiffLine> _walkBack(List<Map<int, int>> trace, List<String> a, List<String> b, int depth) {
  final out = <DiffLine>[];
  var x = a.length, y = b.length;
  for (var d = depth; d > 0; d--) {
    final v = trace[d];
    final k = x - y;
    final down = k == -d || (k != d && v[k - 1]! < v[k + 1]!);
    final prevK = down ? k + 1 : k - 1;
    final prevX = v[prevK]!, prevY = prevX - prevK;
    while (x > prevX && y > prevY) {
      out.add((op: DiffOp.same, text: a[--x]));
      y--;
    }
    if (down) {
      out.add((op: DiffOp.added, text: b[--y]));
    } else {
      out.add((op: DiffOp.removed, text: a[--x]));
    }
  }
  while (x > 0 && y > 0) {
    out.add((op: DiffOp.same, text: a[--x]));
    y--;
  }
  return out.reversed.toList();
}
