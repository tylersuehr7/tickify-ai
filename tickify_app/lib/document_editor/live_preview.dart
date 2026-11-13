/// How the block being edited looks while you type: its Markdown stays as typed, but headings, bold, italic, code,
/// links, list bullets, checkboxes and quotes are styled like they render, with their markers dimmed.
library;

import 'package:flutter/widgets.dart';

import '../common/markdown/prose_style.dart';

/// What a stretch of Markdown is. Several can apply at once (bold inside a link), so they are bit flags.
abstract final class Mark {
  /// Markdown syntax: `**`, `#`, `[[`, a list bullet's spacing. Dimmed.
  static const marker = 1;

  /// `**bold**`.
  static const bold = 2;

  /// `*italic*`.
  static const italic = 4;

  /// `~~struck~~`.
  static const strike = 8;

  /// `` `code` ``.
  static const code = 16;

  /// A link's text, or a wikilink.
  static const link = 32;

  /// A link's URL.
  static const url = 64;

  /// A quote's text.
  static const quote = 128;

  /// A list bullet or number, or a checkbox.
  static const bullet = 256;

  /// The text of a checked task.
  static const done = 512;

  /// A fenced code block's lines.
  static const codeBlock = 1024;
}

/// A stretch of a block's text with the same look: [flags] are [Mark]s; [heading] is 1–6 on a heading line, else 0.
typedef StyledRun = ({int start, int end, int flags, int heading});

final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
final _heading = RegExp(r'^(#{1,6})(\s+)');
final _quote = RegExp(r'^(\s*>\s?)');
final _listItem = RegExp(r'^(\s*)([-*+]|\d+[.)])(\s+)(\[[ xX]\]\s)?');
final _rule = RegExp(r'^\s*([-*_])(\s*\1){2,}\s*$');
final _codeSpan = RegExp(r'(`+)(.+?)\1');
final _wikilink = RegExp(r'(!?\[\[)([^\]\n]+)(\]\])');
final _link = RegExp(r'(!?\[)([^\]\n]+)(\]\()([^)\s]*)(\))');
final _bold = RegExp(r'(\*\*|__)(?=\S)(.+?)(?<=\S)\1');
final _strike = RegExp(r'(~~)(?=\S)(.+?)(?<=\S)~~');
final _italicStar = RegExp(r'(\*)(?=[^\s*])(.+?)(?<=[^\s*])\*');
final _italicUnderscore = RegExp(r'(?<![\w])(_)(?=[^\s_])(.+?)(?<=[^\s_])_(?![\w])');

/// The runs of [text] (one block's Markdown), covering it end to end in order.
List<StyledRun> styleRuns(String text) {
  final flags = List<int>.filled(text.length, 0);
  final heading = List<int>.filled(text.length, 0);
  void mark(int from, int to, int f) {
    for (var k = from; k < to; k++) {
      flags[k] |= f;
    }
  }

  var offset = 0;
  String? fence;
  for (final line in text.split('\n')) {
    final end = offset + line.length;
    if (fence != null) {
      mark(offset, end, Mark.codeBlock);
      if (line.trim().startsWith(fence)) {
        mark(offset, end, Mark.marker);
        fence = null;
      }
    } else if (_fence.firstMatch(line) case final m?) {
      fence = m[1]!.substring(0, 3);
      mark(offset, end, Mark.codeBlock | Mark.marker);
    } else {
      _styleLine(line, offset, mark, heading);
    }
    offset = end + 1; // the line break
  }

  final runs = <StyledRun>[];
  var start = 0;
  for (var k = 1; k <= text.length; k++) {
    if (k == text.length || flags[k] != flags[start] || heading[k] != heading[start]) {
      runs.add((start: start, end: k, flags: flags[start], heading: heading[start]));
      start = k;
    }
  }
  return runs;
}

void _styleLine(String line, int offset, void Function(int, int, int) mark, List<int> heading) {
  var body = 0; // where the inline text starts after the line's own prefix
  if (_rule.hasMatch(line)) {
    mark(offset, offset + line.length, Mark.marker);
    return;
  }
  if (_heading.firstMatch(line) case final m?) {
    for (var k = offset; k < offset + line.length; k++) {
      heading[k] = m[1]!.length;
    }
    mark(offset, offset + m[0]!.length, Mark.marker);
    body = m[0]!.length;
  } else if (_quote.firstMatch(line) case final m?) {
    mark(offset, offset + m[0]!.length, Mark.marker);
    mark(offset + m[0]!.length, offset + line.length, Mark.quote);
    body = m[0]!.length;
  } else if (_listItem.firstMatch(line) case final m?) {
    final bulletAt = m[1]!.length;
    mark(offset + bulletAt, offset + bulletAt + m[2]!.length, Mark.bullet);
    body = m[0]!.length;
    if (m[4] case final box?) {
      final boxAt = bulletAt + m[2]!.length + m[3]!.length;
      mark(offset + boxAt, offset + boxAt + 3, Mark.bullet); // `[x]`, not the space after it
      if (box[1] != ' ') mark(offset + body, offset + line.length, Mark.done);
    }
  }
  _styleInline(line, body, offset, mark);
}

/// Inline marks in [line] from [from] on. Code spans and links go first and are blanked out, so nothing inside
/// them reads as emphasis; bold markers are blanked before italics, so `**` is never two italic stars.
void _styleInline(String line, int from, int offset, void Function(int, int, int) mark) {
  var work = line.replaceRange(0, from, ' ' * from);
  String blank(String s, int a, int b) => s.replaceRange(a, b, ' ' * (b - a));

  for (final m in _codeSpan.allMatches(work).toList()) {
    final open = m[1]!.length;
    mark(offset + m.start, offset + m.end, Mark.code);
    mark(offset + m.start, offset + m.start + open, Mark.marker);
    mark(offset + m.end - open, offset + m.end, Mark.marker);
    work = blank(work, m.start, m.end);
  }
  for (final m in _wikilink.allMatches(work).toList()) {
    final open = m[1]!.length;
    mark(offset + m.start, offset + m.start + open, Mark.marker);
    mark(offset + m.start + open, offset + m.end - 2, Mark.link);
    mark(offset + m.end - 2, offset + m.end, Mark.marker);
    work = blank(work, m.start, m.end);
  }
  for (final m in _link.allMatches(work).toList()) {
    final textAt = m.start + m[1]!.length;
    final textEnd = textAt + m[2]!.length;
    mark(offset + m.start, offset + textAt, Mark.marker);
    mark(offset + textAt, offset + textEnd, Mark.link);
    mark(offset + textEnd, offset + m.end, Mark.marker | Mark.url);
    // The link text may hold emphasis: blank only the syntax and the URL.
    work = blank(blank(work, textEnd, m.end), m.start, textAt);
  }
  for (final m in _bold.allMatches(work).toList()) {
    final n = m[1]!.length;
    mark(offset + m.start, offset + m.end, Mark.bold);
    mark(offset + m.start, offset + m.start + n, Mark.marker);
    mark(offset + m.end - n, offset + m.end, Mark.marker);
    work = blank(blank(work, m.start, m.start + n), m.end - n, m.end);
  }
  for (final m in _strike.allMatches(work).toList()) {
    mark(offset + m.start, offset + m.end, Mark.strike);
    mark(offset + m.start, offset + m.start + 2, Mark.marker);
    mark(offset + m.end - 2, offset + m.end, Mark.marker);
  }
  for (final re in [_italicStar, _italicUnderscore]) {
    for (final m in re.allMatches(work)) {
      mark(offset + m.start, offset + m.end, Mark.italic);
      mark(offset + m.start, offset + m.start + 1, Mark.marker);
      mark(offset + m.end - 1, offset + m.end, Mark.marker);
    }
  }
}

/// The colors and fonts a [LivePreviewController] draws with (from the theme).
class LivePreviewStyle {
  /// Creates the style.
  const LivePreviewStyle({
    required this.marker,
    required this.link,
    required this.dim,
    required this.codeBackground,
    required this.mono,
    this.prose = ProseStyle.standard,
    this.title,
  });

  /// The sizes headings and code are set in.
  final ProseStyle prose;

  /// How a `#` heading looks when it is the note's title (its first block), or null when it is not.
  final TextStyle? title;

  /// Markdown syntax.
  final Color marker;

  /// Links and bullets.
  final Color link;

  /// Quotes and checked tasks.
  final Color dim;

  /// Behind inline code.
  final Color codeBackground;

  /// The code font.
  final TextStyle mono;
}

/// The text of the block being edited, drawn with [styleRuns]: the characters never change, only how they look.
class LivePreviewController extends TextEditingController {
  /// The look; set by the view from the theme before each build.
  LivePreviewStyle? look;

  String? _cachedFor;
  List<StyledRun> _cached = const [];

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final s = look;
    // While an input method is composing, its underline matters more than the styling.
    if (s == null || (withComposing && value.composing.isValid && !value.composing.isCollapsed)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    if (_cachedFor != text) {
      _cached = styleRuns(text);
      _cachedFor = text;
    }
    final base = style ?? const TextStyle();
    return TextSpan(
      style: base,
      children: [for (final r in _cached) TextSpan(text: text.substring(r.start, r.end), style: _styleOf(r, base, s))],
    );
  }

  TextStyle _styleOf(StyledRun r, TextStyle base, LivePreviewStyle s) {
    var out = base;
    final f = r.flags;
    if (r.heading == 1 && s.title != null) {
      out = s.title!.copyWith(height: base.height);
    } else if (r.heading > 0) {
      out = out.copyWith(fontSize: s.prose.headingSize(r.heading), fontWeight: FontWeight.w600);
    }
    if (f & Mark.codeBlock != 0) out = s.mono.copyWith(fontSize: s.prose.code, height: base.height);
    if (f & Mark.bold != 0) out = out.copyWith(fontWeight: FontWeight.w600);
    if (f & Mark.italic != 0) out = out.copyWith(fontStyle: FontStyle.italic);
    if (f & (Mark.strike | Mark.done) != 0) out = out.copyWith(decoration: TextDecoration.lineThrough);
    if (f & Mark.code != 0) {
      out = s.mono.copyWith(fontSize: (out.fontSize ?? 13) - 1, backgroundColor: s.codeBackground, height: base.height);
    }
    if (f & (Mark.quote | Mark.done) != 0) out = out.copyWith(color: s.dim);
    if (f & (Mark.link | Mark.bullet) != 0) out = out.copyWith(color: s.link);
    if (f & Mark.marker != 0) out = out.copyWith(color: s.marker);
    return out;
  }
}
