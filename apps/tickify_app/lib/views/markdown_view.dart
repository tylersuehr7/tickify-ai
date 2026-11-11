import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';

/// `[[target|alias]]` and `![[embed]]` as a `wikilink` element whose `target` attribute is the raw link text.
class _WikiLinkSyntax extends md.InlineSyntax {
  _WikiLinkSyntax() : super(r'!?\[\[([^\]\n]+)\]\]');

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    final raw = match[1]!;
    final bar = raw.indexOf('|');
    final target = bar < 0 ? raw : raw.substring(0, bar);
    final shown = bar < 0 ? target.split('/').last : raw.substring(bar + 1);
    final e = md.Element.text('wikilink', shown)..attributes['target'] = target;
    if (match[0]!.startsWith('!')) e.attributes['embed'] = '1';
    parser.addNode(e);
    return true;
  }
}

/// A note's body for reading: without the frontmatter, the H1, an issue's header line or a milestone's
/// `**Project:**` line, and the Log (shown as Activity).
String noteBody(Note n) {
  final lines = n.text.replaceAll('\r\n', '\n').split('\n');
  final skip = <int>{?n.h1Line, ?n.headerLine?.line};
  if (n.h1Line != null) {
    final k = lines.indexWhere((l) => l.trim().isNotEmpty, n.h1Line! + 1);
    if (k >= 0 && lines[k].startsWith('**Project:**')) skip.add(k);
  }
  final log = n.sections.where((s) => s.name == 'Log').firstOrNull;
  final logEnd = log == null ? null : n.sections.where((s) => s.line > log.line).firstOrNull?.line ?? lines.length;
  final start = n.frontmatterEnd == null ? 0 : n.frontmatterEnd! + 1;
  return [
    for (var k = start; k < lines.length; k++)
      if (!skip.contains(k) && (log == null || k < log.line || k >= logEnd!)) lines[k],
  ].join('\n').trim();
}

/// Parses Markdown (GitHub flavour plus wikilinks) into nodes.
List<md.Node> parseMarkdown(String text) => md.Document(
  extensionSet: md.ExtensionSet.gitHubFlavored,
  inlineSyntaxes: [_WikiLinkSyntax()],
  encodeHtml: false,
).parseLines(text.split('\n'));

/// Read-only Markdown (PRD UX-5): headings, paragraphs, lists and task lists, quotes, code, tables, rules.
/// A wikilink calls [onLink] with its target when [linkable] says it leads somewhere. An embed (`![[…]]`) that
/// [embed] builds a widget for is shown as that widget, as a block (OB-6: board embeds as issue lists).
class MarkdownView extends StatelessWidget {
  /// Renders [text].
  const MarkdownView(this.text, {super.key, this.onLink, this.linkable, this.embed});

  /// Builds the widget for an embed target, or null to show it as a link.
  final Widget? Function(String target)? embed;

  /// The Markdown.
  final String text;

  /// Click on a wikilink.
  final ValueChanged<String>? onLink;

  /// Whether a wikilink target can be followed (others render as plain link text).
  final bool Function(String target)? linkable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final r = _Renderer(t, onLink, linkable, embed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: r.blocks(parseMarkdown(text)));
  }
}

/// One line of inline Markdown (a Log entry's text, a criterion).
class MarkdownInline extends StatelessWidget {
  /// Renders [text] inline.
  const MarkdownInline(this.text, {super.key, this.style, this.onLink, this.linkable});

  /// The Markdown.
  final String text;

  /// Base style (defaults to body).
  final TextStyle? style;

  /// Click on a wikilink.
  final ValueChanged<String>? onLink;

  /// Whether a wikilink target can be followed.
  final bool Function(String target)? linkable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final nodes = md.InlineParser(
      text,
      md.Document(extensionSet: md.ExtensionSet.gitHubFlavored, inlineSyntaxes: [_WikiLinkSyntax()], encodeHtml: false),
    ).parse();
    final r = _Renderer(t, onLink, linkable);
    return Text.rich(TextSpan(children: r.inlines(nodes, style ?? t.body)));
  }
}

class _Renderer {
  _Renderer(this.t, this.onLink, this.linkable, [this.embed]);
  final TickityThemeTokens t;
  final ValueChanged<String>? onLink;
  final bool Function(String target)? linkable;
  final Widget? Function(String target)? embed;

  static const _headingSizes = {'h1': 20.0, 'h2': 16.0, 'h3': 14.0, 'h4': 13.0, 'h5': 13.0, 'h6': 13.0};

  List<Widget> blocks(List<md.Node> nodes, {int depth = 0}) => [
    for (final n in nodes)
      if (n is md.Element) block(n, depth) else if (n.textContent.trim().isNotEmpty) _para([n], t.body),
  ];

  Widget block(md.Element e, int depth) {
    switch (e.tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        return Padding(
          padding: EdgeInsets.only(
            top: e.tag == 'h1' || e.tag == 'h2' ? TickityThemeTokens.s5 : TickityThemeTokens.s4,
            bottom: TickityThemeTokens.s3,
          ),
          child: Text.rich(
            TextSpan(
              children: inlines(
                e.children ?? const [],
                t.body.copyWith(fontSize: _headingSizes[e.tag], fontWeight: FontWeight.w600),
              ),
            ),
          ),
        );
      case 'p':
        return Padding(
          padding: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
          child: _para(e.children ?? const [], t.body),
        );
      case 'ul' || 'ol':
        final ordered = e.tag == 'ol';
        final start = int.tryParse(e.attributes['start'] ?? '') ?? 1;
        final items = (e.children ?? const []).whereType<md.Element>().toList();
        return Padding(
          padding: EdgeInsets.only(bottom: depth == 0 ? TickityThemeTokens.s3 : 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final (k, li) in items.indexed) _item(li, ordered ? '${start + k}.' : '•', depth)],
          ),
        );
      case 'blockquote':
        return Container(
          margin: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
          padding: const EdgeInsets.only(left: TickityThemeTokens.s4),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: t.border, width: 3)),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: t.textDim),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: blocks(e.children ?? const [], depth: depth),
            ),
          ),
        );
      case 'pre':
        return Container(
          margin: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
          padding: const EdgeInsets.all(TickityThemeTokens.s4),
          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(TickityThemeTokens.radius)),
          child: Text(e.textContent.replaceFirst(RegExp(r'\n$'), ''), style: t.mono),
        );
      case 'hr':
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: TickityThemeTokens.s4),
          child: TDivider(),
        );
      case 'table':
        return _table(e);
      default:
        return _para(e.children ?? [e], t.body);
    }
  }

  Widget _item(md.Element li, String marker, int depth) {
    final kids = li.children ?? const <md.Node>[];
    final box = kids.whereType<md.Element>().where((c) => c.tag == 'input').firstOrNull;
    final inline = <md.Node>[], nested = <md.Element>[];
    for (final c in kids) {
      if (c == box) continue;
      if (c is md.Element && const {'ul', 'ol', 'p', 'pre', 'blockquote', 'table'}.contains(c.tag)) {
        // A loose list wraps item text in <p>; treat its first paragraph as the item line.
        if (c.tag == 'p' && inline.isEmpty && nested.isEmpty) {
          inline.addAll(c.children ?? const []);
        } else {
          nested.add(c);
        }
      } else {
        inline.add(c);
      }
    }
    final checked = box?.attributes['checked'] != null;
    final Widget lead = box == null
        ? Padding(
            padding: const EdgeInsets.only(right: TickityThemeTokens.s3),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 10),
              child: Text(marker, style: t.dim, softWrap: false),
            ),
          )
        : Padding(
            padding: const EdgeInsets.only(top: 2, right: TickityThemeTokens.s3),
            child: TaskCheckBox(checked: checked),
          );
    return Padding(
      padding: EdgeInsets.only(left: depth * 18.0, bottom: TickityThemeTokens.s1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              lead,
              Expanded(child: _para(inline, checked ? t.body.copyWith(color: t.textDim) : t.body)),
            ],
          ),
          for (final n in nested) block(n, depth + 1),
        ],
      ),
    );
  }

  Widget _table(md.Element e) {
    final rows = <List<md.Element>>[];
    void walk(md.Element x) {
      for (final c in (x.children ?? const []).whereType<md.Element>()) {
        if (c.tag == 'tr') {
          rows.add((c.children ?? const []).whereType<md.Element>().toList());
        } else {
          walk(c);
        }
      }
    }

    walk(e);
    if (rows.isEmpty) return const SizedBox.shrink();
    final cols = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    return Container(
      margin: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
      child: Table(
        border: TableBorder.all(color: t.border),
        defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
        children: [
          for (final r in rows)
            TableRow(
              children: [
                for (var k = 0; k < cols; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TickityThemeTokens.s3,
                      vertical: TickityThemeTokens.s2,
                    ),
                    child: k < r.length
                        ? _para(
                            r[k].children ?? const [],
                            r[k].tag == 'th' ? t.body.copyWith(fontWeight: FontWeight.w600) : t.body,
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Inline nodes as text, split around any embeds that [embed] builds (each shown as a block between the text).
  Widget _para(List<md.Node> nodes, TextStyle style) {
    final parts = <Widget>[];
    var run = <md.Node>[];
    void flush() {
      if (run.any((n) => n is md.Element || n.textContent.trim().isNotEmpty)) {
        parts.add(Text.rich(TextSpan(children: inlines(run, style))));
      }
      run = [];
    }

    for (final n in nodes) {
      final w = n is md.Element && n.tag == 'wikilink' && n.attributes['embed'] != null
          ? embed?.call(n.attributes['target']!)
          : null;
      if (w == null) {
        run.add(n);
      } else {
        flush();
        parts.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
            child: w,
          ),
        );
      }
    }
    if (parts.isEmpty) return Text.rich(TextSpan(children: inlines(run, style)));
    flush();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts);
  }

  List<InlineSpan> inlines(List<md.Node> nodes, TextStyle style) {
    final out = <InlineSpan>[];
    for (final n in nodes) {
      if (n is md.Text) {
        out.add(TextSpan(text: n.text, style: style));
        continue;
      }
      if (n is! md.Element) continue;
      final kids = n.children ?? const <md.Node>[];
      switch (n.tag) {
        case 'strong':
          out.addAll(inlines(kids, style.copyWith(fontWeight: FontWeight.w600)));
        case 'em':
          out.addAll(inlines(kids, style.copyWith(fontStyle: FontStyle.italic)));
        case 'del':
          out.addAll(inlines(kids, style.copyWith(decoration: TextDecoration.lineThrough)));
        case 'code':
          out.add(
            TextSpan(
              text: n.textContent,
              style: t.mono.copyWith(fontSize: (style.fontSize ?? 13) - 1, backgroundColor: t.raised),
            ),
          );
        case 'a':
          out.addAll(inlines(kids, style.copyWith(color: t.accent)));
        case 'br':
          out.add(TextSpan(text: '\n', style: style));
        case 'wikilink':
          final target = n.attributes['target']!;
          final linkStyle = style.copyWith(color: t.accent);
          if (onLink != null && (linkable?.call(target) ?? false)) {
            out.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: GestureDetector(
                  key: ValueKey('link-$target'),
                  onTap: () => onLink!(target),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text(n.textContent, style: linkStyle),
                  ),
                ),
              ),
            );
          } else {
            out.add(TextSpan(text: n.textContent, style: linkStyle));
          }
        case 'input':
          break;
        default:
          out.addAll(inlines(kids, style));
      }
    }
    return out;
  }
}

/// A task-list checkbox, as drawn in Markdown and for criteria.
class TaskCheckBox extends StatelessWidget {
  /// Creates the box.
  const TaskCheckBox({super.key, required this.checked});

  /// Whether it is ticked.
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: checked ? t.accent : null,
        border: Border.all(color: checked ? t.accent : t.textFaint, width: 1.2),
        borderRadius: BorderRadius.circular(3),
      ),
      child: checked ? CustomPaint(painter: _TickPainter(t.bg)) : null,
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(size.width * .25, size.height * .52)
        ..lineTo(size.width * .43, size.height * .7)
        ..lineTo(size.width * .76, size.height * .32),
      p,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.color != color;
}
