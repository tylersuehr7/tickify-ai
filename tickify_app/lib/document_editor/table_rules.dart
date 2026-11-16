/// Editing a Markdown table one cell at a time. A change rewrites only the row it is in (adding a column rewrites
/// every row), so the rest of the table stays exactly as it was typed.
///
/// Column widths a person set are kept in an HTML comment on the line above the table,
/// `<!-- column widths: 25% 50% 25% -->`: each column's share of the text's width (more than 100% in all scrolls
/// sideways). Markdown readers (Obsidian, GitHub) hide comments, so the table reads the same everywhere. Without one,
/// columns fit their content.
library;

final _delimiter = RegExp(r'^\s*\|?\s*:?-{1,}:?\s*(\|\s*:?-{1,}:?\s*)*\|?\s*$');

final _widthsLine = RegExp(r'^\s*<!--\s*column widths:([^>]*)-->\s*$');

/// [block] as its column widths line (if it has one) and the table's own lines (header, delimiter, body).
({String? widths, List<String> lines}) _parts(String block) {
  final lines = block.split('\n');
  return lines.length > 2 && _widthsLine.hasMatch(lines.first)
      ? (widths: lines.first, lines: lines.sublist(1))
      : (widths: null, lines: lines);
}

/// [lines] under the widths line [widths], if any.
String _join(String? widths, List<String> lines) => [?widths, ...lines].join('\n');

/// Whether [block] is a table: a header row, a delimiter row (`| --- |`) and any body rows (under its column widths,
/// if it has them).
bool isTable(String block) {
  final lines = _parts(block).lines;
  return lines.length >= 2 && lines[0].contains('|') && _delimiter.hasMatch(lines[1]) && lines[1].contains('-');
}

/// The widths a person gave [block]'s columns, as percentages of the text's width, one per column; null when it has
/// none (its columns fit their content), or they don't read, or there are not as many as columns.
List<double>? tableWidths(String block) {
  final line = _parts(block).widths;
  if (line == null) return null;
  final values = [
    for (final w in _widthsLine.firstMatch(line)![1]!.trim().split(RegExp(r'\s+')))
      double.tryParse(w.replaceFirst(RegExp(r'%$'), '')),
  ];
  if (values.any((v) => v == null || v <= 0) || values.length != tableRows(block).first.length) return null;
  return values.cast<double>();
}

String _widthsComment(List<double> percents) =>
    '<!-- column widths: ${[for (final p in percents) '${p.round().clamp(1, 999)}%'].join(' ')} -->';

/// [block] with its columns' widths set to [percents] (of the text's width, one per column); rounded to whole
/// percents. With null, its columns go back to fitting their content.
String setTableWidths(String block, List<double>? percents) {
  final p = _parts(block);
  return _join(percents == null ? null : _widthsComment(percents), p.lines);
}

/// The widths line for a table that gained a column at [at] (as wide as the others are on average) or lost column
/// [removed]; null when it had no widths.
String? _widthsAfter(String block, {int? at, int? removed}) {
  final w = tableWidths(block);
  if (w == null) return _parts(block).widths;
  final out = [...w];
  if (removed != null) out.removeAt(removed);
  if (at != null) out.insert(at.clamp(0, out.length), w.reduce((a, b) => a + b) / w.length);
  return _widthsComment(out);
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
  final lines = _parts(block).lines;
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
  final p = _parts(block);
  final lines = [...p.lines];
  final rows = tableRows(block);
  final cells = [...rows[row]];
  cells[col] = _escape(value);
  lines[row == 0 ? 0 : row + 1] = _line(cells);
  return _join(p.widths, lines);
}

/// [block] with an empty row added after row [after] (0 is the header; by default, at the end).
String addRow(String block, {int? after}) {
  final p = _parts(block);
  final lines = [...p.lines];
  final width = tableRows(block).first.length;
  final at = after == null ? lines.length : (after == 0 ? 2 : after + 2);
  lines.insert(at.clamp(2, lines.length), _line(List.filled(width, '')));
  return _join(p.widths, lines);
}

/// [block] with an empty column (headed `Column`) inserted at [at] (by default, and at the end, after the last one).
/// Every row is rewritten; the delimiter row keeps each column's alignment, and set widths make room for it.
String addColumn(String block, {int? at}) {
  final lines = _parts(block).lines;
  final rows = tableRows(block);
  final width = rows.first.length;
  if (at == null || at >= width) {
    final out = [
      _line([...rows[0], 'Column']),
      '${lines[1].trimRight().replaceFirst(RegExp(r'\|$'), '').trimRight()} | --- |',
      for (final r in rows.skip(1)) _line([...r, '']),
    ];
    return _join(_widthsAfter(block, at: width), out);
  }
  final k = at < 0 ? 0 : at;
  List<String> insert(List<String> cells, String value) => [...cells.take(k), value, ...cells.skip(k)];
  return _join(_widthsAfter(block, at: k), [
    _line(insert(rows[0], 'Column')),
    _line(insert(_alignments(lines[1], width), '---')),
    for (final r in rows.skip(1)) _line(insert(r, '')),
  ]);
}

/// [block] without column [col]; a table's only column stays (a table needs one). Every row is rewritten; the
/// delimiter row keeps the other columns' alignment.
String removeColumn(String block, int col) {
  final lines = _parts(block).lines;
  final rows = tableRows(block);
  final width = rows.first.length;
  if (width <= 1 || col < 0 || col >= width) return block;
  List<String> without(List<String> cells) => [...cells.take(col), ...cells.skip(col + 1)];
  return _join(_widthsAfter(block, removed: col), [
    _line(without(rows[0])),
    _line(without(_alignments(lines[1], width))),
    for (final r in rows.skip(1)) _line(without(r)),
  ]);
}

/// The delimiter row's cells (`---`, `:--`, `--:`), one per column: [width] of them.
List<String> _alignments(String delimiter, int width) {
  final cells = rowCells(delimiter);
  return [for (var k = 0; k < width; k++) k < cells.length && cells[k].isNotEmpty ? cells[k] : '---'];
}

/// [block] without body row [row] (the header stays).
String removeRow(String block, int row) {
  if (row == 0) return block;
  final p = _parts(block);
  return _join(p.widths, [...p.lines]..removeAt(row + 1));
}

/// How wide each column is drawn, in pixels, when [available] is the text's width and [natural] each column's
/// width with its content on one line. Set [percents] (from [tableWidths]) win, each at least [min]. Otherwise the
/// columns fit their content: all of it when it fits; when it does not, columns that fit a fair share keep their
/// width and the rest share what is left equally (their text wraps), none narrower than [min]. A table wider than
/// [available] (only when [min]s or set widths add up past it) scrolls sideways.
List<double> tableColumnWidths({
  required List<double> natural,
  required double available,
  List<double>? percents,
  double min = 72,
}) {
  if (percents != null && percents.length == natural.length) {
    return [for (final p in percents) (p / 100 * available).clamp(min, double.infinity)];
  }
  final wants = [for (final n in natural) n < min ? min : n];
  if (wants.fold(0.0, (a, b) => a + b) <= available) return wants;
  final out = List<double?>.filled(wants.length, null);
  var room = available, left = wants.length;
  // Water-filling: a column narrower than the fair share of what is left keeps its width; repeat until none does.
  for (var changed = true; changed && left > 0;) {
    changed = false;
    final share = room / left;
    for (var c = 0; c < wants.length; c++) {
      if (out[c] == null && wants[c] <= share) {
        out[c] = wants[c];
        room -= wants[c];
        left--;
        changed = true;
      }
    }
  }
  final share = left == 0 ? 0.0 : room / left;
  return [for (var c = 0; c < wants.length; c++) out[c] ?? (share < min ? min : share)];
}
