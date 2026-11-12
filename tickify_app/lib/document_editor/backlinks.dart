import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/markdown/markdown_view.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import 'link_preview.dart';

/// "Linked from": every note that mentions the note at [path], each with the lines that do (at most three); a click
/// opens it. Nothing at all when no note does.
class Backlinks extends StatelessWidget {
  /// Creates the list.
  const Backlinks({super.key, required this.repository, required this.nav, required this.path});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The note mentioned.
  final String path;

  @override
  Widget build(BuildContext context) {
    final ws = repository.workspace;
    if (ws == null) return const SizedBox.shrink();
    final links = backlinksTo(ws, path);
    if (links.isEmpty) return const SizedBox.shrink();
    final bySource = <String, List<Backlink>>{};
    for (final b in links) {
      (bySource[b.path] ??= []).add(b);
    }
    return Padding(
      key: const ValueKey('backlinks'),
      padding: const EdgeInsets.only(top: ThemeTokens.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const TText('Linked from', kind: TextKind.heading),
              const SizedBox(width: ThemeTokens.s3),
              TText('${bySource.length}', kind: TextKind.small),
            ],
          ),
          const SizedBox(height: ThemeTokens.s3),
          for (final MapEntry(key: from, value: lines) in bySource.entries)
            _Source(ws: ws, path: from, lines: lines, onOpen: () => nav.go(targetForPath(ws, from))),
        ],
      ),
    );
  }
}

class _Source extends StatefulWidget {
  const _Source({required this.ws, required this.path, required this.lines, required this.onOpen});
  final Workspace ws;
  final String path;
  final List<Backlink> lines;
  final VoidCallback onOpen;

  @override
  State<_Source> createState() => _SourceState();
}

class _SourceState extends State<_Source> {
  var _hover = false;

  /// A line as context: without its list marker or checkbox.
  static String _context(String line) =>
      line.replaceFirst(RegExp(r'^(\s*([-*+]|\d+[.)])\s+(\[[ xX]\]\s+)?|\s*>\s?|#{1,6}\s+)'), '');

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final d = describeNote(widget.ws, widget.path);
    final shown = widget.lines.take(3).toList();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('backlink-${widget.path}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2 + 2),
          decoration: BoxDecoration(
            color: _hover ? t.hover : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (d.glyph case final glyph?) ...[StatusIcon(glyph), const SizedBox(width: ThemeTokens.s3)],
                  if (d.kicker case final kicker?) ...[
                    TText(kicker, kind: TextKind.mono),
                    const SizedBox(width: ThemeTokens.s3),
                  ],
                  Expanded(
                    child: Text(
                      d.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
              for (final b in shown)
                Padding(
                  padding: const EdgeInsets.only(top: ThemeTokens.s1 + 2, left: ThemeTokens.s1),
                  child: MarkdownInline(_context(b.text), style: t.small.copyWith(color: t.textDim)),
                ),
              if (widget.lines.length > shown.length)
                Padding(
                  padding: const EdgeInsets.only(top: ThemeTokens.s1 + 2, left: ThemeTokens.s1),
                  child: TText('and ${widget.lines.length - shown.length} more', kind: TextKind.small),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
