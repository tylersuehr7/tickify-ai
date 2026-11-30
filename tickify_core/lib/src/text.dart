import 'model.dart';
import 'note.dart';
import 'problem.dart';

/// The result of a text-level write: the new text, or a refusal (TDP TD-5).
sealed class TextResult {
  const TextResult();
}

/// The new text.
final class TextOk extends TextResult {
  /// Creates a result.
  const TextOk(this.text);

  /// The note's new text.
  final String text;
}

/// Refused; nothing changes.
final class TextRefused extends TextResult {
  /// Creates a refusal.
  const TextRefused(this.problem);

  /// Why.
  final Problem problem;
}

/// A note's text as lines, keeping its line ending, final newline and BOM (format/v2.md F-36).
final class Lines {
  /// Splits [text] the same way `parseNote` does, so field spans and body line numbers index [lines] directly.
  factory Lines.of(String text) {
    final bom = text.startsWith('﻿');
    var body = bom ? text.substring(1) : text;
    final crlf = text.contains('\r\n');
    final finalNewline = text.endsWith('\n');
    if (finalNewline) body = body.substring(0, body.length - (body.endsWith('\r\n') ? 2 : 1));
    final lines = [for (final l in body.split('\n')) l.endsWith('\r') ? l.substring(0, l.length - 1) : l];
    return Lines._(lines, crlf ? '\r\n' : '\n', finalNewline, bom);
  }

  Lines._(this.lines, this.eol, this.finalNewline, this.bom);

  /// The lines, without line endings. Mutable.
  final List<String> lines;

  /// `\n` or `\r\n`.
  final String eol;

  /// Whether the text ends with a line break.
  final bool finalNewline;

  /// Whether the text starts with a byte-order mark.
  final bool bom;

  /// Joins the lines back with the original line ending, final newline and BOM.
  String get text => '${bom ? '﻿' : ''}${lines.join(eol)}${finalNewline ? eol : ''}';
}

enum _Shape { emptyValue, emptyList, scalar, quotedScalar, blockList, flowList, multiline, map }

_Shape _shapeOf(List<String> lines, Field f) {
  final first = lines[f.startLine];
  final rest = first.substring(first.indexOf(':') + 1).trim();
  final multi = f.endLine > f.startLine;
  if (rest.isEmpty) {
    if (!multi) return _Shape.emptyValue;
    final items = lines.sublist(f.startLine + 1, f.endLine + 1);
    return items.every((l) => RegExp(r'^\s*- ').hasMatch(l) || l.trim() == '-') ? _Shape.blockList : _Shape.map;
  }
  if (rest == '[]') return _Shape.emptyList;
  if (rest.startsWith('[')) return _Shape.flowList;
  if (rest.startsWith('{')) return _Shape.map;
  if (rest.startsWith('|') || rest.startsWith('>') || multi) return _Shape.multiline;
  if (rest.startsWith('"')) return _Shape.quotedScalar;
  return _Shape.scalar;
}

final _reserved = RegExp(r'^(true|false|yes|no|on|off|null|~)$', caseSensitive: false);
final _numeric = RegExp(r'^[-+]?(\d[\d_]*(\.\d*)?|\.\d+)([eE][-+]?\d+)?$|^0x[0-9a-fA-F]+$|^0o[0-7]+$');

/// Whether a text value must be double-quoted to read back as the same string in YAML.
bool needsQuotes(String s) =>
    s.isEmpty ||
    s != s.trim() ||
    '[]{},#&*!|>\'"%@`'.contains(s[0]) ||
    s.startsWith('- ') ||
    s.startsWith('? ') ||
    s.startsWith(': ') ||
    s.contains(': ') ||
    s.contains(' #') ||
    s.endsWith(':') ||
    _reserved.hasMatch(s) ||
    _numeric.hasMatch(s);

/// A YAML scalar for [v] as TickifyAI writes it: numbers and booleans plain, null empty, text plain unless
/// [needsQuotes] or [quote], wikilinks always quoted (format/v2.md F-14).
String yamlScalar(Object? v, {bool quote = false}) {
  if (v == null) return '';
  if (v is num || v is bool) return '$v';
  final s = '$v';
  if (quote || s.startsWith('[[') || needsQuotes(s)) {
    return '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  }
  return s;
}

TextRefused _refuse(Note n, String code, String message, {int? line}) =>
    TextRefused(Problem(code, message, path: n.path, line: line));

List<String> _keyLines(String key, Object? value, {bool quote = false}) {
  if (value is List) {
    if (value.isEmpty) return ['$key: []'];
    return ['$key:', for (final v in value) '  - ${yamlScalar(v)}'];
  }
  final s = yamlScalar(value, quote: quote);
  return [s.isEmpty ? '$key:' : '$key: $s'];
}

/// Sets frontmatter [key] to [value] (null, text, number, bool, or a `List` of text), changing only that key's
/// lines. A missing key is inserted after the nearest key before it in [order], or at the end. Refuses
/// (`unsupported-yaml`) when the current shape is one TickifyAI doesn't write (TDP TD-5), or the note has no
/// frontmatter.
TextResult setField(Note note, String key, Object? value, {List<String> order = const []}) {
  if (note.frontmatterEnd == null) return _refuse(note, 'no-frontmatter', 'the note has no frontmatter');
  final l = Lines.of(note.text);
  final f = note.fields[key];
  if (f == null) {
    l.lines.insertAll(_insertAt(note, key, order), _keyLines(key, value));
    return TextOk(l.text);
  }
  final shape = _shapeOf(l.lines, f);
  final ok = switch (shape) {
    _Shape.emptyValue || _Shape.emptyList => true,
    _Shape.scalar || _Shape.quotedScalar => value is! List,
    _Shape.blockList => value is List || value == null,
    _Shape.flowList || _Shape.multiline || _Shape.map => false,
  };
  if (!ok) {
    return _refuse(
      note,
      'unsupported-yaml',
      '$key is written as ${shape.name}; TickifyAI only changes scalars and '
          'block lists (edit it by hand)',
      line: f.startLine,
    );
  }
  final replacement = _keyLines(key, value, quote: shape == _Shape.quotedScalar && value is String);
  l.lines.replaceRange(f.startLine, f.endLine + 1, replacement);
  return TextOk(l.text);
}

/// Rewrites frontmatter [key] as [value] in TickifyAI's form whatever its current shape (lint fixes only, e.g.
/// re-quoting a recovered unquoted wikilink).
TextResult rewriteField(Note note, String key, Object? value) {
  final f = note.fields[key];
  if (f == null) return setField(note, key, value);
  final l = Lines.of(note.text)..lines.replaceRange(f.startLine, f.endLine + 1, _keyLines(key, value));
  return TextOk(l.text);
}

/// Adds [item] to list [key] (block style; an empty or missing list becomes a block list). Adding an item already
/// present changes nothing.
TextResult addListItem(Note note, String key, String item, {List<String> order = const []}) {
  final current = note.list(key);
  if (current.contains(item)) return TextOk(note.text);
  final f = note.fields[key];
  if (f != null) {
    final l = Lines.of(note.text);
    if (_shapeOf(l.lines, f) == _Shape.blockList) {
      l.lines.insert(f.endLine + 1, '  - ${yamlScalar(item)}');
      return TextOk(l.text);
    }
  }
  return setField(note, key, [...current, item], order: order);
}

/// Removes [item] from list [key]; the last item leaves `key: []`. Removing an absent item changes nothing.
TextResult removeListItem(Note note, String key, String item) {
  final current = note.list(key);
  if (!current.contains(item)) return TextOk(note.text);
  final f = note.fields[key]!;
  final l = Lines.of(note.text);
  if (_shapeOf(l.lines, f) == _Shape.blockList && current.length > 1) {
    final index = current.indexOf(item);
    final itemLines = [
      for (var i = f.startLine + 1; i <= f.endLine; i++)
        if (RegExp(r'^\s*- ').hasMatch(l.lines[i])) i,
    ];
    if (itemLines.length == current.length) {
      l.lines.removeAt(itemLines[index]);
      return TextOk(l.text);
    }
  }
  return setField(note, key, [...current]..remove(item));
}

/// Removes frontmatter [key] and its lines. Removing an absent key changes nothing.
TextResult removeField(Note note, String key) {
  final f = note.fields[key];
  if (f == null) return TextOk(note.text);
  final l = Lines.of(note.text);
  l.lines.removeRange(f.startLine, f.endLine + 1);
  return TextOk(l.text);
}

int _insertAt(Note note, String key, List<String> order) {
  final at = order.indexOf(key);
  if (at >= 0) {
    for (var i = at - 1; i >= 0; i--) {
      final prev = note.fields[order[i]];
      if (prev != null) return prev.endLine + 1;
    }
    for (var i = at + 1; i < order.length; i++) {
      final next = note.fields[order[i]];
      if (next != null) return next.startLine;
    }
  }
  return note.frontmatterEnd!;
}

// ---- Body (format/v2.md F-20…F-24) -------------------------------------------------------------------------------

/// The header line for an issue (F-21): the milestone link (if it is in one), the priority, then `**Epic**` or the
/// parent link (if any).
String formatHeaderLine({String? milestoneLink, required String priorityName, String? parentLink, bool epic = false}) {
  final parts = [if (milestoneLink != null) '**Milestone:** $milestoneLink', '**Priority:** $priorityName'];
  if (epic) {
    parts.add('**Epic**');
  } else if (parentLink != null) {
    parts.add('**Parent:** $parentLink');
  }
  return parts.join(' · ');
}

/// Replaces the header line with [header], or inserts it under the H1 when the note has none.
TextResult setHeaderLine(Note note, String header) {
  final l = Lines.of(note.text);
  final h = note.headerLine;
  if (h != null) {
    l.lines[h.line] = header;
    return TextOk(l.text);
  }
  final h1 = note.h1Line;
  if (h1 == null) return _refuse(note, 'no-h1', 'the note has no H1 to put a header line under');
  if (h1 + 1 < l.lines.length && l.lines[h1 + 1].trim().isEmpty) {
    l.lines.insertAll(h1 + 2, [header, '']);
  } else {
    l.lines.insertAll(h1 + 1, ['', header, '']);
  }
  return TextOk(l.text);
}

/// Replaces the H1's text with [h1].
TextResult setH1(Note note, String h1) {
  if (note.h1Line == null) return _refuse(note, 'no-h1', 'the note has no H1');
  final l = Lines.of(note.text);
  l.lines[note.h1Line!] = '# $h1';
  return TextOk(l.text);
}

/// Checks or unchecks criterion [index] (0-based, in note order). Only the box characters change (F-23).
TextResult toggleCriterion(Note note, int index, bool checked) {
  if (index < 0 || index >= note.criteria.length) {
    return _refuse(note, 'no-criterion', 'there is no criterion ${index + 1} (the note has ${note.criteria.length})');
  }
  final c = note.criteria[index];
  if (c.checked == checked) return TextOk(note.text);
  final l = Lines.of(note.text);
  final line = l.lines[c.line];
  l.lines[c.line] = '${line.substring(0, 3)}${checked ? 'x' : ' '}${line.substring(4)}';
  return TextOk(l.text);
}

/// Appends `- [ ] text` after the last criterion in [section] (`Acceptance criteria`), or under
/// the heading when the section has none. Refuses (`no-section`) when the section is missing.
TextResult addCriterion(Note note, String text, {String section = 'Acceptance criteria'}) {
  final s = note.sections.where((x) => x.name == section).firstOrNull;
  if (s == null) return _refuse(note, 'no-section', 'the note has no ## $section');
  final inSection = note.criteria.where((c) => c.section == section).toList();
  final at = inSection.isEmpty ? s.line + 1 : inSection.last.endLine + 1;
  final l = Lines.of(note.text)..lines.insert(at, '- [ ] ${_oneLine(text)}');
  return TextOk(l.text);
}

const _criteriaSectionNames = {'Acceptance criteria'};

/// Replaces the lines of section `## [section]` (up to the next `##` heading) with [text] (F-22). A blank line after
/// the heading, and one before the next heading, are kept as the section had them. Criteria sections and `Log` are
/// refused (`not-editable`), as is a missing section that is not one of the optional ones (`no-section`: those are
/// added in their place, and removed when emptied) or [text] with a `#`/`##` heading outside a fence
/// (`heading-in-section`).
TextResult setSectionText(Note note, String section, String text) {
  if (_criteriaSectionNames.contains(section) || section == 'Log') {
    return _refuse(note, 'not-editable', '## $section is changed with its own edits, not as prose');
  }
  var k = note.sections.indexWhere((x) => x.name == section);
  // A note from before version 2 has its description under `## Why`: written, it is `## Description`.
  final renames = k < 0 && section == 'Description' ? note.sections.indexWhere((x) => x.name == 'Why') : -1;
  if (renames >= 0) k = renames;
  // Optional sections come and go with their text; so does an epic's old `## Exit criteria`, which only ever goes.
  final optional = optionalIssueSections.contains(section) || (k >= 0 && section == 'Exit criteria');
  if (k < 0 && !optional && section != 'Description') {
    return _refuse(note, 'no-section', 'the note has no ## $section');
  }
  final fresh = text.replaceAll('\r\n', '\n').split('\n');
  while (fresh.isNotEmpty && fresh.first.trim().isEmpty) {
    fresh.removeAt(0);
  }
  while (fresh.isNotEmpty && fresh.last.trim().isEmpty) {
    fresh.removeLast();
  }
  String? fence;
  for (final l in fresh) {
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('# ') || l.startsWith('## ')) {
      return _refuse(note, 'heading-in-section', 'a section\'s text cannot hold a # or ## heading: "$l"');
    }
  }
  final l = Lines.of(note.text);
  if (k < 0) {
    // A section the note lacks goes in its place (F-22).
    if (fresh.isEmpty) return TextOk(note.text);
    const order = ['Description', 'Why', ...optionalIssueSections];
    final after = order.indexOf(section);
    // Right after the last section that goes before it; with none, before the first section there is.
    final before = note.sections.lastIndexWhere((x) {
      final at = order.indexOf(x.name);
      return at >= 0 && at < after;
    });
    final next = before + 1 < note.sections.length ? note.sections[before + 1] : null;
    if (next == null) {
      while (l.lines.isNotEmpty && l.lines.last.trim().isEmpty) {
        l.lines.removeLast();
      }
      l.lines.addAll(['', '## $section', ...fresh]);
    } else {
      l.lines.insertAll(next.line, ['## $section', ...fresh, '']);
    }
    return TextOk(l.text);
  }
  if (fresh.isEmpty && optional) {
    // Emptied: an optional section goes, heading and all.
    final from = note.sections[k].line;
    final to = k + 1 < note.sections.length ? note.sections[k + 1].line : l.lines.length;
    l.lines.removeRange(from, to);
    while (to == l.lines.length + (to - from) && l.lines.isNotEmpty && l.lines.last.trim().isEmpty) {
      l.lines.removeLast(); // it was the last section: no blank lines left hanging
    }
    return TextOk(l.text);
  }
  if (renames >= 0) l.lines[note.sections[k].line] = '## Description';
  final start = note.sections[k].line + 1;
  final end = k + 1 < note.sections.length ? note.sections[k + 1].line : l.lines.length;
  final old = l.lines.sublist(start, end);
  final gapBefore = old.isNotEmpty && old.first.trim().isEmpty && old.any((x) => x.trim().isNotEmpty);
  final last = end < l.lines.length;
  final replacement = [
    if (gapBefore && fresh.isNotEmpty) '',
    ...fresh,
    // A blank line before the next heading; at the end of the file, none.
    if (last) '',
  ];
  l.lines.replaceRange(start, end, replacement);
  return TextOk(l.text);
}

/// Appends a Log line (F-24): after the last Log line, under `## Log` when it has none, or in a new `## Log` section
/// at the end. Line breaks in [entry] become spaces; [entry] is the whole line (`- YYYY-MM-DD…: text`).
TextResult appendLog(Note note, String entry) {
  final line = _oneLine(entry);
  final l = Lines.of(note.text);
  final s = note.sections.where((x) => x.name == 'Log').firstOrNull;
  if (s == null) {
    while (l.lines.isNotEmpty && l.lines.last.trim().isEmpty) {
      l.lines.removeLast();
    }
    l.lines.addAll(['', '## Log', line]);
    return TextOk(l.text);
  }
  final at = note.log.isNotEmpty ? note.log.last.line + 1 : s.line + 1;
  l.lines.insert(at, line);
  return TextOk(l.text);
}

String _oneLine(String s) => s.replaceAll(RegExp(r'\s*\r?\n\s*'), ' ').trim();

/// The result of [merge3].
sealed class Merge3Result {
  const Merge3Result();
}

/// Merged lines.
final class Merged extends Merge3Result {
  /// Creates the result.
  const Merged(this.lines);

  /// The merged lines.
  final List<String> lines;
}

/// Both sides changed the same base lines differently; [baseLine] is the first such line (0-based, in base).
final class MergeConflict extends Merge3Result {
  /// Creates the result.
  const MergeConflict(this.baseLine);

  /// The first conflicting line of base.
  final int baseLine;
}

/// A line-level three-way merge (diff3): the changes from [base] to [ours] and from [base] to [theirs], applied
/// together. Changes that touch different base lines merge, even when adjacent; identical changes merge; two
/// different changes to the same lines (or two different insertions at the same place) conflict. Large inputs
/// (more than 4M line pairs) conflict rather than spend the time.
Merge3Result merge3(List<String> base, List<String> ours, List<String> theirs) {
  final a = _hunks(base, ours), b = _hunks(base, theirs);
  if (a == null || b == null) return const MergeConflict(0);
  final out = <String>[];
  var pos = 0, i = 0, j = 0;
  while (i < a.length || j < b.length) {
    final ha = i < a.length ? a[i] : null, hb = j < b.length ? b[j] : null;
    _Hunk next;
    if (ha != null && hb != null && _overlap(ha, hb)) {
      if (ha.start == hb.start && ha.end == hb.end && _same(ha.lines, hb.lines)) {
        next = ha;
        i++;
        j++;
      } else {
        return MergeConflict(ha.start < hb.start ? ha.start : hb.start);
      }
    } else if (hb == null || (ha != null && (ha.start < hb.start || (ha.start == hb.start && ha.end <= hb.end)))) {
      next = ha!;
      i++;
    } else {
      next = hb;
      j++;
    }
    out.addAll(base.sublist(pos, next.start));
    out.addAll(next.lines);
    pos = next.end;
  }
  out.addAll(base.sublist(pos));
  return Merged(out);
}

/// Base lines [start, end) replaced by [lines].
final class _Hunk {
  const _Hunk(this.start, this.end, this.lines);
  final int start, end;
  final List<String> lines;
}

bool _same(List<String> x, List<String> y) {
  if (x.length != y.length) return false;
  for (var k = 0; k < x.length; k++) {
    if (x[k] != y[k]) return false;
  }
  return true;
}

/// Whether two hunks touch the same base lines. Two insertions (empty ranges) overlap only at the same point; an
/// insertion overlaps a replacement only strictly inside it.
bool _overlap(_Hunk x, _Hunk y) {
  final xi = x.start == x.end, yi = y.start == y.end;
  if (xi && yi) return x.start == y.start;
  if (xi) return x.start > y.start && x.start < y.end;
  if (yi) return y.start > x.start && y.start < x.end;
  return x.start < y.end && y.start < x.end;
}

/// The changes from [base] to [other] as hunks in base order, from a longest common subsequence of lines.
List<_Hunk>? _hunks(List<String> base, List<String> other) {
  // Trim the common prefix and suffix first: edits are small, files are not.
  var pre = 0;
  while (pre < base.length && pre < other.length && base[pre] == other[pre]) {
    pre++;
  }
  var suf = 0;
  while (suf < base.length - pre &&
      suf < other.length - pre &&
      base[base.length - 1 - suf] == other[other.length - 1 - suf]) {
    suf++;
  }
  final x = base.sublist(pre, base.length - suf), y = other.sublist(pre, other.length - suf);
  if (x.isEmpty && y.isEmpty) return const [];
  if (x.length * y.length > 4000000) return null;
  final n = x.length, m = y.length;
  final lcs = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var p = n - 1; p >= 0; p--) {
    for (var q = m - 1; q >= 0; q--) {
      lcs[p][q] = x[p] == y[q]
          ? lcs[p + 1][q + 1] + 1
          : (lcs[p + 1][q] >= lcs[p][q + 1] ? lcs[p + 1][q] : lcs[p][q + 1]);
    }
  }
  final hunks = <_Hunk>[];
  var p = 0, q = 0, hs = -1, hq = -1;
  void close() {
    if (hs >= 0) {
      hunks.add(_Hunk(pre + hs, pre + p, y.sublist(hq, q)));
      hs = -1;
    }
  }

  while (p < n || q < m) {
    if (p < n && q < m && x[p] == y[q]) {
      close();
      p++;
      q++;
    } else {
      if (hs < 0) {
        hs = p;
        hq = q;
      }
      if (q < m && (p >= n || lcs[p][q + 1] >= lcs[p + 1][q])) {
        q++;
      } else {
        p++;
      }
    }
  }
  close();
  return hunks;
}
