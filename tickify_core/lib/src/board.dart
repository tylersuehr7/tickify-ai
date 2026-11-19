/// `Board.base` texts (format/v1.md F-32). TickifyAI reads a board's view names and the folder its issues come from, adds
/// a view for a new milestone, and points the folder back at its project. Edits are line-based, so everything else in
/// the file (views people made, formulas, comments, key order) stays byte for byte.
library;

import 'model.dart';

final _topKey = RegExp(r'^[A-Za-z_][\w-]*:');
final _viewName = RegExp(r'''^name:\s*(?:"((?:[^"\\]|\\.)*)"|'([^']*)'|(.*?))\s*$''');
final _inFolder = RegExp(r'''file\.inFolder\("((?:[^"\\]|\\.)*)"\)''');
final _priorityFormula = RegExp(r'^\s+priority_name:', multiLine: true);

/// The names of [board]'s views.
Set<String> boardViewNames(String board) {
  final lines = _lines(board);
  final views = _views(lines);
  if (views == null) return {};
  final (start, end) = views;
  final dash = _itemIndent(lines, start, end);
  final names = <String>{};
  for (var i = start + 1; i < end; i++) {
    final l = lines[i];
    final indent = l.length - l.trimLeft().length;
    var rest = l.trimLeft();
    if (indent == dash && rest.startsWith('- ')) {
      rest = rest.substring(2).trimLeft();
    } else if (indent != dash + 2) {
      continue;
    }
    final m = _viewName.firstMatch(rest);
    if (m != null) names.add((m[1]?.replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!) ?? m[2] ?? m[3])!);
  }
  return names;
}

/// The folder [board]'s own filter takes issues from (`file.inFolder("…")` before `views:`), and its 0-based line;
/// null when it has none.
({String folder, int line})? boardIssuesFolder(String board) {
  final lines = _lines(board);
  final end = _views(lines)?.$1 ?? lines.length;
  for (var i = 0; i < end; i++) {
    final m = _inFolder.firstMatch(lines[i]);
    if (m != null) return (folder: m[1]!.replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!), line: i);
  }
  return null;
}

/// [board] with its own filter's folder (see [boardIssuesFolder]) set to [folder]; unchanged when it has none.
String setBoardIssuesFolder(String board, String folder) {
  final at = boardIssuesFolder(board);
  if (at == null) return board;
  final lines = board.split('\n');
  final escaped = folder.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  lines[at.line] = lines[at.line].replaceFirst(_inFolder, 'file.inFolder("$escaped")');
  return lines.join('\n');
}

/// [board] with a table view named [milestone] (`M<n>`) showing that milestone's issues, after the other views. The
/// columns follow the board TickifyAI makes; the priority column only when the board defines its formula.
String addBoardView(String board, String milestone) {
  final eol = board.contains('\r\n') ? '\r\n' : '\n';
  final lines = _lines(board);
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  final views = _views(lines);
  if (views == null) lines.add('views:');
  final (start, end) = views ?? (lines.length - 1, lines.length);
  if (lines[start].trim() != 'views:') lines[start] = 'views:'; // `views: []`
  var at = end;
  while (at > start + 1 && lines[at - 1].trim().isEmpty) {
    at--;
  }
  final p = ' ' * _itemIndent(lines, start, end);
  lines.insertAll(at, [
    '$p- type: table',
    '$p  name: $milestone',
    '$p  filters:',
    '$p    and:',
    '$p      - milestone == "$milestone"',
    '$p  order:',
    '$p    - file.name',
    '$p    - status',
    if (_priorityFormula.hasMatch(board)) '$p    - formula.priority_name',
    '$p    - labels',
    '$p  sort:',
    '$p    - property: file.name',
    '$p      direction: ASC',
  ]);
  return '${lines.join(eol)}$eol';
}

List<String> _lines(String text) => [
  for (final l in text.split('\n')) l.endsWith('\r') ? l.substring(0, l.length - 1) : l,
];

/// The top-level `views:` line and the line after its block (the next top-level key, or the end).
(int, int)? _views(List<String> lines) {
  final start = lines.indexWhere((l) => l.startsWith('views:'));
  if (start < 0) return null;
  var end = start + 1;
  while (end < lines.length && !_topKey.hasMatch(lines[end])) {
    end++;
  }
  return (start, end);
}

/// The indent of the views list's `- ` items (2 when it has none).
int _itemIndent(List<String> lines, int start, int end) {
  for (var i = start + 1; i < end; i++) {
    final t = lines[i].trimLeft();
    if (t.startsWith('- ')) return lines[i].length - t.length;
  }
  return 2;
}

/// Whether [folder], a board's issues folder, lies outside [project]'s folder: the project folder was renamed or
/// moved after the board was written, so the board shows nothing.
bool boardFolderIsStale(Project project, String folder) =>
    folder != project.folder && !folder.startsWith('${project.folder}/');
