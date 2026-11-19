import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;

import '../theme.dart';
import '../widgets.dart';
import 'prose_style.dart';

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
    if (bar < 0) e.attributes['bare'] = '1'; // no alias: what it shows may be the name of what it leads to
    if (match[0]!.startsWith('!')) e.attributes['embed'] = '1';
    parser.addNode(e);
    return true;
  }
}

/// Parses Markdown (GitHub flavour plus wikilinks: `wikilink` elements with a `target`, and `embed` when `![[…]]`) into
/// fresh nodes, safe to change.
List<md.Node> parseMarkdownFresh(String text, {bool encodeHtml = false}) => md.Document(
  extensionSet: md.ExtensionSet.gitHubFlavored,
  inlineSyntaxes: [_WikiLinkSyntax()],
  encodeHtml: encodeHtml,
).parseLines(text.split('\n'));

/// Parses Markdown like [parseMarkdownFresh]. The last few hundred results are kept (do not change them), so a
/// document re-rendered while one of its blocks is typed into parses only that block again.
List<md.Node> parseMarkdown(String text) {
  final hit = _parsed.remove(text);
  if (hit != null) return _parsed[text] = hit; // most recently used last
  final nodes = parseMarkdownFresh(text);
  _parsed[text] = nodes;
  if (_parsed.length > 400) _parsed.remove(_parsed.keys.first);
  return nodes;
}

final _parsed = <String, List<md.Node>>{};

/// What a wikilink without an alias shows, for everything rendered below it: links are written by ID
/// (`[[ORB-007]]`, format/v2.md F-31), and read as the names of what they lead to (`ORB-007 Lint`).
class LinkTitles extends InheritedWidget {
  /// Shows [titleOf]'s answer for each bare link under [child]; a link it has no answer for shows its target.
  const LinkTitles({super.key, required this.titleOf, required super.child});

  /// The words for a link to [target], or null to show the target itself.
  final String? Function(String target) titleOf;

  /// The nearest one's [titleOf], if any.
  static String? Function(String target)? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LinkTitles>()?.titleOf;

  @override
  bool updateShouldNotify(LinkTitles old) => true;
}

/// Read-only Markdown (PRD UX-5): headings, paragraphs, lists and task lists, quotes, code, tables, rules.
/// A wikilink calls [onLink] with its target when [linkable] says it leads somewhere, and shows [preview]'s card
/// while hovered; one that leads nowhere calls [onCreate] when clicked, if given. An embed (`![[…]]`, or an image
/// `![alt](src)`) that [embed] builds a widget for is shown as that widget, as a block (OB-6: embedded projects and
/// milestones as issue lists). With [onToggleTask], task boxes can be clicked: it gets the task's place among the text's tasks.
class MarkdownView extends StatelessWidget {
  /// Renders [text].
  const MarkdownView(
    this.text, {
    super.key,
    this.onLink,
    this.linkable,
    this.embed,
    this.preview,
    this.onCreate,
    this.onToggleTask,
    this.codeBlock,
    this.title = false,
  });

  /// Whether a `#` heading here is the note's title (a document's first block), set at the title size.
  final bool title;

  /// Builds the widget for a fenced code block in [language] (a diagram), or null to show its code.
  final Widget? Function(String language, String code)? codeBlock;

  /// Builds the card shown while a wikilink to [target] is hovered, or null for none.
  final Widget? Function(String target)? preview;

  /// Click on a wikilink that leads nowhere (makes what it names).
  final ValueChanged<String>? onCreate;

  /// Click on the [n]th task box.
  final ValueChanged<int>? onToggleTask;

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
    final r = _Renderer(t, onLink, linkable, embed, preview, onCreate, onToggleTask, codeBlock)
      ..prose = ProseTheme.of(context)
      ..titleOf = LinkTitles.maybeOf(context)
      ..title = title;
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
    final r = _Renderer(t, onLink, linkable)..titleOf = LinkTitles.maybeOf(context);
    return Text.rich(TextSpan(children: r.inlines(nodes, style ?? t.body)));
  }
}

class _Renderer {
  _Renderer(
    this.t,
    this.onLink,
    this.linkable, [
    this.embed,
    this.preview,
    this.onCreate,
    this.onToggleTask,
    this.codeBlock,
  ]);
  final ThemeTokens t;

  /// What a bare wikilink shows ([LinkTitles]).
  String? Function(String target)? titleOf;
  final ValueChanged<String>? onLink;
  final bool Function(String target)? linkable;
  final Widget? Function(String target)? embed;
  final Widget? Function(String target)? preview;
  final ValueChanged<String>? onCreate;
  final ValueChanged<int>? onToggleTask;
  final Widget? Function(String language, String code)? codeBlock;

  /// How many task boxes have been drawn so far (each one's place, for [onToggleTask]).
  var _tasks = 0;

  /// The sizes text is set in (a note's, from Settings; the app's own for inline text).
  ProseStyle prose = ProseStyle.standard;

  /// Whether a `#` heading is the note's title.
  bool title = false;

  late final TextStyle _body = prose.bodyStyle(t);

  List<Widget> blocks(List<md.Node> nodes, {int depth = 0}) => [
    for (final n in nodes)
      if (n is md.Element)
        block(n, depth)
      // An HTML comment is a note to whoever reads the source (a table's column widths): hidden, as Obsidian does.
      else if (n.textContent.trim().isNotEmpty && !_comment.hasMatch(n.textContent))
        _para([n], _body),
  ];

  static final _comment = RegExp(r'^\s*<!--[\s\S]*-->\s*$');

  Widget block(md.Element e, int depth) {
    switch (e.tag) {
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        return Padding(
          padding: EdgeInsets.only(
            top: e.tag == 'h1' || e.tag == 'h2' ? ThemeTokens.s5 : ThemeTokens.s4,
            bottom: ThemeTokens.s3,
          ),
          child: Text.rich(
            TextSpan(
              children: inlines(
                e.children ?? const [],
                title && e.tag == 'h1' ? prose.titleStyle(t) : prose.headingStyle(t, int.parse(e.tag.substring(1))),
              ),
            ),
          ),
        );
      case 'p':
        return Padding(
          padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
          child: _para(e.children ?? const [], _body),
        );
      case 'ul' || 'ol':
        final ordered = e.tag == 'ol';
        final start = int.tryParse(e.attributes['start'] ?? '') ?? 1;
        final items = (e.children ?? const []).whereType<md.Element>().toList();
        return Padding(
          padding: EdgeInsets.only(bottom: depth == 0 ? ThemeTokens.s3 : 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final (k, li) in items.indexed) _item(li, ordered ? '${start + k}.' : '•', depth)],
          ),
        );
      case 'blockquote':
        return Container(
          margin: const EdgeInsets.only(bottom: ThemeTokens.s3),
          padding: const EdgeInsets.only(left: ThemeTokens.s4),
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
        final code = e.children?.whereType<md.Element>().firstOrNull;
        final language = code?.attributes['class']?.replaceFirst('language-', '');
        final custom = language == null
            ? null
            : codeBlock?.call(language, e.textContent.replaceFirst(RegExp(r'\n$'), ''));
        if (custom != null) return custom;
        return Container(
          margin: const EdgeInsets.only(bottom: ThemeTokens.s3),
          padding: const EdgeInsets.all(ThemeTokens.s4),
          decoration: BoxDecoration(color: t.raised, borderRadius: BorderRadius.circular(ThemeTokens.radius)),
          child: Text(e.textContent.replaceFirst(RegExp(r'\n$'), ''), style: prose.codeStyle(t)),
        );
      case 'hr':
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: ThemeTokens.s4),
          child: TDivider(),
        );
      case 'table':
        return _table(e);
      default:
        return _para(e.children ?? [e], _body);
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
            padding: const EdgeInsets.only(right: ThemeTokens.s3),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 10),
              child: Text(marker, style: t.dim, softWrap: false),
            ),
          )
        : Padding(
            padding: const EdgeInsets.only(top: 2, right: ThemeTokens.s3),
            child: _taskBox(checked),
          );
    return Padding(
      padding: EdgeInsets.only(left: depth * 18.0, bottom: ThemeTokens.s1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              lead,
              Expanded(child: _para(inline, checked ? _body.copyWith(color: t.textDim) : _body)),
            ],
          ),
          for (final n in nested) block(n, depth + 1),
        ],
      ),
    );
  }

  Widget _taskBox(bool checked) {
    final n = _tasks++;
    final toggle = onToggleTask;
    if (toggle == null) return TaskCheckBox(checked: checked);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        key: ValueKey('task-$n'),
        behavior: HitTestBehavior.opaque,
        onTap: () => toggle(n),
        child: TaskCheckBox(checked: checked),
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
      margin: const EdgeInsets.only(bottom: ThemeTokens.s3),
      child: Table(
        border: TableBorder.all(color: t.border),
        defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
        children: [
          for (final r in rows)
            TableRow(
              children: [
                for (var k = 0; k < cols; k++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
                    child: k < r.length
                        ? _para(
                            r[k].children ?? const [],
                            r[k].tag == 'th' ? _body.copyWith(fontWeight: FontWeight.w600) : _body,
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
      final w = switch (n) {
        md.Element(tag: 'wikilink') when n.attributes['embed'] != null => embed?.call(n.attributes['target']!),
        md.Element(tag: 'img') => embed?.call(Uri.decodeFull(n.attributes['src'] ?? '')),
        _ => null,
      };
      if (w == null) {
        run.add(n);
      } else {
        flush();
        parts.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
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
              style: t.mono.copyWith(
                fontSize: (style.fontSize ?? 13) - 1,
                height: style.height,
                backgroundColor: t.raised,
              ),
            ),
          );
        case 'a':
          out.addAll(inlines(kids, style.copyWith(color: t.accent)));
        case 'br':
          out.add(TextSpan(text: '\n', style: style));
        case 'wikilink':
          final target = n.attributes['target']!;
          final label = n.attributes['bare'] == null ? n.textContent : titleOf?.call(target) ?? n.textContent;
          final linkStyle = style.copyWith(color: t.accent);
          if (onLink != null && (linkable?.call(target) ?? false)) {
            Widget link = GestureDetector(
              key: ValueKey('link-$target'),
              onTap: () => onLink!(target),
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Text(label, style: linkStyle),
              ),
            );
            if (preview != null) link = HoverCard(card: () => preview!(target), child: link);
            out.add(
              WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: link),
            );
          } else if (onCreate != null) {
            // Leads nowhere yet: a dashed underline, and a click makes it.
            out.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: GestureDetector(
                  key: ValueKey('create-link-$target'),
                  onTap: () => onCreate!(target),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text(
                      label,
                      style: style.copyWith(
                        color: t.accent.withValues(alpha: .7),
                        decoration: TextDecoration.underline,
                        decorationStyle: TextDecorationStyle.dashed,
                        decorationColor: t.accent.withValues(alpha: .5),
                      ),
                    ),
                  ),
                ),
              ),
            );
          } else {
            out.add(TextSpan(text: label, style: linkStyle));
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

/// Shows [card] in a popover below [child] while the pointer rests on it (after a short pause), as long as the
/// pointer stays on the child or the card.
class HoverCard extends StatefulWidget {
  /// Wraps [child].
  const HoverCard({super.key, required this.card, required this.child});

  /// Builds the card; null shows nothing.
  final Widget? Function() card;

  /// What is hovered.
  final Widget child;

  @override
  State<HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<HoverCard> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _timer;
  var _onChild = false, _onCard = false;

  void _update() {
    _timer?.cancel();
    if (_onChild || _onCard) {
      if (!_portal.isShowing) _timer = Timer(const Duration(milliseconds: 350), _portal.show);
    } else {
      _timer = Timer(const Duration(milliseconds: 120), () {
        if (mounted && !_onChild && !_onCard) _portal.hide();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) {
          final card = widget.card();
          if (card == null) return const SizedBox.shrink();
          return Positioned(
            left: 0,
            top: 0,
            child: CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomLeft,
              offset: const Offset(0, 6),
              child: MouseRegion(
                onEnter: (_) => _onCard = true,
                onExit: (_) {
                  _onCard = false;
                  _update();
                },
                child: card,
              ),
            ),
          );
        },
        child: MouseRegion(
          onEnter: (_) {
            _onChild = true;
            _update();
          },
          onExit: (_) {
            _onChild = false;
            _update();
          },
          child: widget.child,
        ),
      ),
    );
  }
}
