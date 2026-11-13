/// What keys do to the Markdown of the block being edited: continuing lists, indenting, wrapping a selection in
/// bold or a link, turning a pasted URL into a link, and noticing a `/` command or a `[[` link being typed. Each rule
/// takes the text and selection and returns the new ones (or null when it does not apply). No widgets.
library;

import 'package:flutter/services.dart';

final _item = RegExp(r'^(\s*)([-*+]|(\d+)([.)]))(\s+)(\[[ xX]\]\s)?');
final _quotePrefix = RegExp(r'^(\s*>\s?)');
final _url = RegExp(r'^(https?://|mailto:)\S+$');

/// The line around [at] in [text]: where it starts and ends.
({int start, int end}) lineAt(String text, int at) {
  final start = at <= 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
  final nl = text.indexOf('\n', at);
  return (start: start, end: nl < 0 ? text.length : nl);
}

TextEditingValue _value(String text, int caret) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret),
);

/// Enter in a list item, a task or a quote: the next line starts the same way (a number counts up, a new task is
/// open). Enter on an item with nothing typed after its marker ends the list instead: the marker goes, and on the
/// last line a blank line follows, so what comes next is a paragraph of its own. Null outside lists and quotes.
TextEditingValue? continueOnEnter(TextEditingValue v) {
  if (!v.selection.isValid || !v.selection.isCollapsed) return null;
  final text = v.text, at = v.selection.baseOffset;
  final line = lineAt(text, at);
  final current = text.substring(line.start, line.end);
  final String prefix, next;
  if (_item.firstMatch(current) case final m?) {
    prefix = m[0]!;
    final number = m[3] == null ? null : int.parse(m[3]!);
    final marker = number == null ? m[2]! : '${number + 1}${m[4]}';
    next = '${m[1]}$marker${m[5]}${m[6] == null ? '' : '[ ] '}';
  } else if (_quotePrefix.firstMatch(current) case final m?) {
    prefix = m[0]!;
    next = prefix;
  } else {
    return null;
  }
  if (at < line.start + prefix.length) return null; // the caret is in the marker itself
  if (current.trim() == prefix.trim()) {
    // An empty item: end the list (on the last line, with a blank line after, so a new block starts).
    final last = line.end == text.length;
    final before = text.substring(0, line.start);
    if (last) return _value('$before\n', before.length + 1);
    return _value(before + text.substring(line.end + 1), line.start);
  }
  return _value(text.replaceRange(at, at, '\n$next'), at + 1 + next.length);
}

/// Tab (or Shift+Tab with [outdent]) on list items: the selected items move one level in or out. One level is the
/// width of the parent item's marker (`- ` is two spaces, `1. ` three), so the item nests under it. Null when no
/// selected line is a list item.
TextEditingValue? indentItems(TextEditingValue v, {required bool outdent}) {
  if (!v.selection.isValid) return null;
  final text = v.text;
  final first = lineAt(text, v.selection.start), last = lineAt(text, v.selection.end);
  final lines = text.substring(first.start, last.end).split('\n');
  if (!lines.any(_item.hasMatch)) return null;

  final above = text.substring(0, first.start).split('\n').reversed.where(_item.hasMatch).toList();
  final lead = (_item.firstMatch(lines.firstWhere(_item.hasMatch))![1]!).length;
  int step;
  if (outdent) {
    final parent = above.map((l) => _item.firstMatch(l)!).where((m) => m[1]!.length < lead).firstOrNull;
    step = parent == null ? lead : lead - parent[1]!.length;
  } else {
    final sibling = above.map((l) => _item.firstMatch(l)!).where((m) => m[1]!.length <= lead).firstOrNull;
    step = sibling == null ? 2 : sibling[1]!.length + sibling[2]!.length + sibling[5]!.length - lead;
    if (step <= 0) step = 2;
  }
  if (step == 0) return v;

  var shift = 0, startShift = 0;
  final out = <String>[];
  for (final (k, l) in lines.indexed) {
    if (!_item.hasMatch(l)) {
      out.add(l);
      continue;
    }
    final String changed;
    if (outdent) {
      final spaces = l.length - l.trimLeft().length;
      changed = l.substring(step.clamp(0, spaces));
    } else {
      changed = '${' ' * step}$l';
    }
    if (k == 0) startShift = changed.length - l.length;
    shift += changed.length - l.length;
    out.add(changed);
  }
  final newText = text.replaceRange(first.start, last.end, out.join('\n'));
  int moved(int offset, int delta) => (offset + delta).clamp(first.start, newText.length);
  return TextEditingValue(
    text: newText,
    selection: TextSelection(
      baseOffset: moved(v.selection.start, startShift),
      extentOffset: moved(v.selection.end, shift),
    ),
  );
}

/// ⌘B, ⌘I, ⌘E, ⇧⌘X: the selection wrapped in [marker] (`**`, `*`, `` ` ``, `~~`), or unwrapped when it already
/// is. With nothing selected, a pair is typed with the caret between.
TextEditingValue wrapSelection(TextEditingValue v, String marker) {
  final text = v.text, sel = v.selection;
  if (!sel.isValid) return v;
  final n = marker.length, a = sel.start, b = sel.end;
  // Already wrapped around the selection: unwrap.
  if (a >= n && b + n <= text.length && text.substring(a - n, a) == marker && text.substring(b, b + n) == marker) {
    final out = text.replaceRange(b, b + n, '').replaceRange(a - n, a, '');
    return TextEditingValue(
      text: out,
      selection: TextSelection(baseOffset: a - n, extentOffset: b - n),
    );
  }
  final chosen = text.substring(a, b);
  if (chosen.length >= 2 * n && chosen.startsWith(marker) && chosen.endsWith(marker)) {
    final inner = chosen.substring(n, chosen.length - n);
    return TextEditingValue(
      text: text.replaceRange(a, b, inner),
      selection: TextSelection(baseOffset: a, extentOffset: a + inner.length),
    );
  }
  return TextEditingValue(
    text: text.replaceRange(a, b, '$marker$chosen$marker'),
    selection: TextSelection(baseOffset: a + n, extentOffset: b + n),
  );
}

/// ⌘K: the selection becomes a link's text, with the caret where the URL goes; with nothing selected, an empty link
/// with the caret in its text.
TextEditingValue insertLink(TextEditingValue v) {
  final text = v.text, sel = v.selection;
  if (!sel.isValid) return v;
  final chosen = text.substring(sel.start, sel.end);
  final link = '[$chosen]()';
  final caret = sel.start + (chosen.isEmpty ? 1 : chosen.length + 3);
  return _value(text.replaceRange(sel.start, sel.end, link), caret);
}

/// Pasting a URL over selected text links the text to it. Null when nothing is selected or [pasted] is no URL.
TextEditingValue? pasteAsLink(TextEditingValue v, String pasted) {
  final sel = v.selection, url = pasted.trim();
  if (!sel.isValid || sel.isCollapsed || !_url.hasMatch(url)) return null;
  final chosen = v.text.substring(sel.start, sel.end);
  if (chosen.contains('\n')) return null;
  final link = '[$chosen]($url)';
  return _value(v.text.replaceRange(sel.start, sel.end, link), sel.start + link.length);
}

/// Typing `[[` closes it: `]]` goes after the caret, so the link being typed is always whole. [before] is the value
/// before the keystroke. Null unless that keystroke typed the second `[`.
TextEditingValue? closeWikilink(TextEditingValue before, TextEditingValue after) {
  final at = after.selection.baseOffset;
  if (!after.selection.isCollapsed || at < 2 || after.text.length != before.text.length + 1) return null;
  if (after.text.substring(at - 2, at) != '[[' || after.text.startsWith(']]', at)) return null;
  if (at >= 3 && after.text[at - 3] == '[') return null;
  return TextEditingValue(text: after.text.replaceRange(at, at, ']]'), selection: after.selection);
}

/// The `/` command being typed: a `/` at the start of a line (or after a space) and the word typed after it, up to
/// the caret. [start] is where the `/` is.
({int start, String query})? slashQuery(TextEditingValue v) {
  if (!v.selection.isValid || !v.selection.isCollapsed) return null;
  final at = v.selection.baseOffset;
  final line = lineAt(v.text, at);
  final m = RegExp(r'(^|\s)/([A-Za-z0-9 ]{0,24})$').firstMatch(v.text.substring(line.start, at));
  if (m == null || m[2]!.startsWith(' ')) return null;
  return (start: line.start + m.start + m[1]!.length, query: m[2]!);
}

/// The `[[link` being typed: what is between `[[` and the caret. [start] is where that text starts (after `[[`).
({int start, String query})? wikilinkQuery(TextEditingValue v) {
  if (!v.selection.isValid || !v.selection.isCollapsed) return null;
  final at = v.selection.baseOffset;
  final m = RegExp(r'\[\[([^\[\]\n|#]*)$').firstMatch(v.text.substring(0, at));
  if (m == null) return null;
  return (start: m.start + 2, query: m[1]!);
}

/// The `[[query` at [start] (up to the caret, and the `]]` after it) replaced by [link] (a whole `[[…]]`), with the
/// caret after it.
TextEditingValue completeWikilink(TextEditingValue v, int start, String link) {
  final at = v.selection.baseOffset;
  final end = v.text.startsWith(']]', at) ? at + 2 : at;
  return _value(v.text.replaceRange(start - 2, end, link), start - 2 + link.length);
}

/// What a `/` command does to the block: changes how the current line starts, or puts a block of its own there.
sealed class SlashAction {
  const SlashAction();
}

/// The current line starts with [prefix] instead of any heading, list or quote marker it had.
final class LinePrefix extends SlashAction {
  /// Creates the action.
  const LinePrefix(this.prefix);

  /// `# `, `- `, `1. `, `- [ ] `, `> `, or empty for plain text.
  final String prefix;
}

/// [text] goes in as a block of its own, with the caret at [caret] within it. [thenParagraph] adds an empty block
/// after it to type into (a divider).
final class InsertBlock extends SlashAction {
  /// Creates the action.
  const InsertBlock(this.text, this.caret, {this.thenParagraph = false});

  /// The block's Markdown.
  final String text;

  /// Where the caret goes in it.
  final int caret;

  /// Whether typing continues in a new paragraph after it.
  final bool thenParagraph;
}

/// Text typed at the caret, with the caret at [caret] within it (`[[]]` for a link).
final class InsertText extends SlashAction {
  /// Creates the action.
  const InsertText(this.text, this.caret);

  /// What is typed.
  final String text;

  /// Where the caret goes in it.
  final int caret;
}

final _linePrefix = RegExp(r'^(\s*)(#{1,6}\s+|>\s?|(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s)?)?');

/// The `/command` from [start] to the caret removed, then [action] applied.
TextEditingValue applySlash(TextEditingValue v, int start, SlashAction action) {
  final at = v.selection.baseOffset;
  final text = v.text.replaceRange(start, at, '');
  switch (action) {
    case InsertText(text: final inserted, :final caret):
      return _value(text.replaceRange(start, start, inserted), start + caret);
    case LinePrefix(:final prefix):
      final line = lineAt(text, start);
      final current = text.substring(line.start, line.end);
      final old = _linePrefix.firstMatch(current)![0]!;
      final indent = old.length - old.trimLeft().length;
      final keep = prefix.isEmpty || prefix.startsWith('#') ? '' : current.substring(0, indent);
      final changed = '$keep$prefix${current.substring(old.length)}';
      final caret = (start - line.start - old.length).clamp(0, current.length) + keep.length + prefix.length;
      return _value(text.replaceRange(line.start, line.end, changed), line.start + caret);
    case InsertBlock(text: final block, :final caret, :final thenParagraph):
      final line = lineAt(text, start);
      final lineEmpty = text.substring(line.start, line.end).trim().isEmpty;
      // On an empty line, the block takes the line's place; otherwise it goes after the line.
      final before = lineEmpty ? text.substring(0, line.start) : text.substring(0, line.end);
      final after = lineEmpty ? text.substring(line.end) : text.substring(line.end);
      final head = before.trim().isEmpty ? '' : '${before.replaceFirst(RegExp(r'\n*$'), '')}\n\n';
      final tail = after.trim().isEmpty
          ? (thenParagraph ? '\n\n' : '')
          : '\n\n${after.replaceFirst(RegExp(r'^\n*'), '')}';
      final out = '$head$block$tail';
      return _value(out, thenParagraph && after.trim().isEmpty ? out.length : head.length + caret);
  }
}

/// [block] with its [index]th task (counting every `- [ ]`/`- [x]` line from 0) ticked or unticked; unchanged when
/// it has no such task.
String toggleTask(String block, int index) {
  final box = RegExp(r'^(\s*(?:[-*+]|\d+[.)])\s+\[)([ xX])(\])', multiLine: true);
  final matches = box.allMatches(block).toList();
  if (index < 0 || index >= matches.length) return block;
  final m = matches[index];
  final at = m.start + m[1]!.length;
  return block.replaceRange(at, at + 1, m[2] == ' ' ? 'x' : ' ');
}

/// Whether [body] has nothing but (at most) a heading: a document just created, which opens ready to type in.
bool isBlankBody(String body) {
  final t = body.trim();
  return t.isEmpty || RegExp(r'^#[^\n]*$').hasMatch(t);
}

/// One heading in a document's outline: its block, its level (`#` is 1) and its text without Markdown.
typedef OutlineEntry = ({int block, int level, String text});

final _headingLine = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');

/// The outline of a document: the headings among its [visible] blocks (by index into [blocks]), in order. The note's
/// own title ([titleBlock], when there is one) is left out: the outline is what is under it.
List<OutlineEntry> outlineOf(List<String> blocks, Iterable<int> visible, {int? titleBlock}) => [
  for (final i in visible)
    if (i != titleBlock)
      if (_headingLine.firstMatch(blocks[i].split('\n').first) case final m?)
        if (plainText(m[2]!) case final text when text.isNotEmpty) (block: i, level: m[1]!.length, text: text),
];

/// Inline Markdown [text] as it reads: emphasis, code and strike marks dropped, links and wikilinks as the words they
/// show.
String plainText(String text) => text
    .replaceAllMapped(RegExp(r'!?\[\[([^\]|#]*)(?:#[^\]|]*)?(?:\|([^\]]*))?\]\]'), (m) => m[2] ?? m[1]!)
    .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'(\*\*|__|~~|`)'), '')
    .replaceAllMapped(RegExp(r'(^|\W)[*_](\S(?:.*?\S)?)[*_](?=\W|$)'), (m) => '${m[1]}${m[2]}')
    .trim();

/// Which outline entry the reader is in: the last one whose heading's top ([tops], in order, measured from the top
/// of the view) has scrolled to within [reach] of the top; null above the first. At the end of the page ([atEnd]),
/// where the last sections can never reach the top, it is the last heading on screen (above [viewHeight]).
int? currentOutlineEntry(List<double> tops, {double reach = 96, bool atEnd = false, double viewHeight = 0}) {
  int? out;
  for (final (k, top) in tops.indexed) {
    if (top <= reach || (atEnd && top < viewHeight)) out = k;
  }
  return out;
}
