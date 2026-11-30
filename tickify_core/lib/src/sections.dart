/// Changes to a note's sections that need nothing but its text, so the converter (which reads no model) and the
/// edits share them.
library;

final _criterionLine = RegExp(r'^- \[[ xX]\] (.*)$');
final _onlyALink = RegExp(r'^\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\](?:\s*\([^)]*\))?\s*$');

/// The lines of [text] that are `## ` headings outside fenced code (F-22, F-25): each one's index and name.
List<(int, String)> _headings(List<String> lines) {
  final out = <(int, String)>[];
  String? fence;
  for (final (k, raw) in lines.indexed) {
    final l = raw.trimRight(), t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('## ')) {
      out.add((k, l.substring(3).trim()));
    }
  }
  return out;
}

/// The issue ID a link target names: the last part of its path, up to the first space.
String _linkId(String target) => target.trim().split('/').last.split(' ').first;

/// [text], an epic's, without its `## Exit criteria` section (F-26: an epic has no criteria, it is finished when its
/// issues are). Nothing a person wrote is lost: a criterion that only links to one of the epic's issues (those in its
/// `## Issues` list, and [children]) is dropped, as the list already says it; every other line is kept as a plain
/// list item at the end of `## Goal` (or `## Description`), or under a `## Goal` where the section was when the epic
/// has neither. [text] without the section is returned as it is.
String withoutExitCriteria(String text, {Set<String> children = const {}}) {
  final lines = text.split('\n');
  final eol = lines.length > 1 && lines.first.endsWith('\r') ? '\r' : '';
  var heads = _headings(lines);
  final at = heads.indexWhere((h) => h.$2 == 'Exit criteria');
  if (at < 0) return text;
  final start = heads[at].$1;
  final end = at + 1 < heads.length ? heads[at + 1].$1 : lines.length;

  final own = {...children};
  final list = heads.indexWhere((h) => h.$2 == 'Issues');
  if (list >= 0) {
    final to = list + 1 < heads.length ? heads[list + 1].$1 : lines.length;
    for (final l in lines.sublist(heads[list].$1 + 1, to)) {
      for (final m in RegExp(r'\[\[([^\]|#]+)').allMatches(l)) {
        own.add(_linkId(m[1]!));
      }
    }
  }

  final kept = <String>[];
  for (final raw in lines.sublist(start + 1, end)) {
    final l = raw.trimRight();
    if (l.isEmpty) continue;
    final criterion = _criterionLine.firstMatch(l);
    if (criterion == null) {
      kept.add(l);
      continue;
    }
    final link = _onlyALink.firstMatch(criterion[1]!);
    if (link != null && own.contains(_linkId(link[1]!))) continue;
    kept.add('- ${criterion[1]}');
  }

  // At the end of the file, the blank lines that set the section apart go with it.
  final last = end == lines.length;
  lines.removeRange(start, end);
  if (last) {
    final newline = text.endsWith('\n');
    while (lines.isNotEmpty && lines.last.trim().isEmpty) {
      lines.removeLast();
    }
    if (newline) lines.add('');
  }
  if (kept.isEmpty) return lines.join('\n');

  heads = _headings(lines);
  var home = heads.indexWhere((h) => h.$2 == 'Goal');
  if (home < 0) home = heads.indexWhere((h) => h.$2 == 'Description');
  if (home < 0) {
    final goal = ['## Goal$eol', for (final k in kept) '$k$eol'];
    if (last) {
      final pos = lines.isNotEmpty && lines.last.isEmpty ? lines.length - 1 : lines.length;
      lines.insertAll(pos, [eol, ...goal]);
    } else {
      lines.insertAll(start, [...goal, eol]);
    }
    return lines.join('\n');
  }
  final from = heads[home].$1 + 1;
  var to = home + 1 < heads.length ? heads[home + 1].$1 : lines.length;
  while (to > from && lines[to - 1].trim().isEmpty) {
    to--;
  }
  lines.insertAll(to, [if (to > from) eol, for (final k in kept) '$k$eol']);
  return lines.join('\n');
}
