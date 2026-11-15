/// Editing a Markdown table one cell at a time. A change rewrites only the row it is in (adding a column rewrites
/// every row), so the rest of the table stays exactly as it was typed.
library;

final _delimiter = RegExp(r'^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)*\|?\s*$');

/// Whether [block] is a table: a header row, a delimiter row (`| --- |`) and any body rows.
bool isTable(String block) {
  final lines = block.split('\n');
  return lines.length >= 2 && lines[0].contains('|') && _delimiter.hasMatch(lines[1]) && lines[1].contains('-');
}

/// The cells of one table row's line, trimmed; `\|` is a pipe inside a cell.
List<String> rowCells(String line) {
  var s = line.trim();
  if (s.startsWith('|')) s = s.substring(1);
  if (s.endsWith('|') && !s.endsWith(r'\|')) s = s.substring(0, s.length - 1);
  final cells = <String>[];
  final cell = StringBuffer();
  for (var k = 0; k < s.length; k++) {
    if (s[k] == r'\' && k + 1 < s.length && s[k + 1] == '|') {
      cell.write(r'\|');
      k++;
    } else if (s[k] == '|') {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(s[k]);
    }
  }
  cells.add(cell.toString().trim());
  return cells;
}

/// The table's rows of cells: the header first, then the body (the delimiter row is not a row of cells). Every row
/// has as many cells as the widest one.
List<List<String>> tableRows(String block) {
  final lines = block.split('\n');
  final rows = [rowCells(lines[0]), for (final l in lines.skip(2)) rowCells(l)];
  final width = rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b);
  return [
    for (final r in rows) [...r, for (var k = r.length; k < width; k++) ''],
  ];
}

String _line(List<String> cells) => '| ${cells.join(' | ')} |';

String _escape(String value) => value.replaceAll('\n', ' ').replaceAll(RegExp(r'(?<!\\)\|'), r'\|').trim();

/// [block] with cell [col] of row [row] (0 is the header) set to [value].
String setCell(String block, int row, int col, String value) {
  final lines = block.split('\n');
  final rows = tableRows(block);
  final cells = [...rows[row]];
  cells[col] = _escape(value);
  lines[row == 0 ? 0 : row + 1] = _line(cells);
  return lines.join('\n');
}

/// [block] with an empty row added after row [after] (0 is the header; by default, at the end).
String addRow(String block, {int? after}) {
  final lines = block.split('\n');
  final width = tableRows(block).first.length;
  final at = after == null ? lines.length : (after == 0 ? 2 : after + 2);
  lines.insert(at.clamp(2, lines.length), _line(List.filled(width, '')));
  return lines.join('\n');
}

/// [block] with an empty column (headed `Column`) inserted at [at] (by default, and at the end, after the last one).
/// Every row is rewritten; the delimiter row keeps each column's alignment.
String addColumn(String block, {int? at}) {
  final lines = block.split('\n');
  final rows = tableRows(block);
  final width = rows.first.length;
  if (at == null || at >= width) {
    final out = [
      _line([...rows[0], 'Column']),
      '${lines[1].trimRight().replaceFirst(RegExp(r'\|$'), '').trimRight()} | --- |',
      for (final r in rows.skip(1)) _line([...r, '']),
    ];
    return out.join('\n');
  }
  final k = at < 0 ? 0 : at;
  List<String> insert(List<String> cells, String value) => [...cells.take(k), value, ...cells.skip(k)];
  return [
    _line(insert(rows[0], 'Column')),
    _line(insert(_alignments(lines[1], width), '---')),
    for (final r in rows.skip(1)) _line(insert(r, '')),
  ].join('\n');
}

/// [block] without column [col]; a table's only column stays (a table needs one). Every row is rewritten; the
/// delimiter row keeps the other columns' alignment.
String removeColumn(String block, int col) {
  final lines = block.split('\n');
  final rows = tableRows(block);
  final width = rows.first.length;
  if (width <= 1 || col < 0 || col >= width) return block;
  List<String> without(List<String> cells) => [...cells.take(col), ...cells.skip(col + 1)];
  return [
    _line(without(rows[0])),
    _line(without(_alignments(lines[1], width))),
    for (final r in rows.skip(1)) _line(without(r)),
  ].join('\n');
}

/// The delimiter row's cells (`---`, `:--`, `--:`), one per column: [width] of them.
List<String> _alignments(String delimiter, int width) {
  final cells = rowCells(delimiter);
  return [for (var k = 0; k < width; k++) k < cells.length && cells[k].isNotEmpty ? cells[k] : '---'];
}

/// [block] without body row [row] (the header stays).
String removeRow(String block, int row) {
  if (row == 0) return block;
  final lines = block.split('\n')..removeAt(row + 1);
  return lines.join('\n');
}
