import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'page_header.dart';
import 'shell_scope.dart';

/// One heading and the folder whose documents it lists.
class DocGroup {
  /// Creates a group: documents under [folder], listed under [label] (empty: no heading).
  const DocGroup(this.label, this.folder);

  /// The heading.
  final String label;

  /// Workspace-relative folder.
  final String folder;
}

/// A document in a list: its note and the path below its group's folder.
typedef DocEntry = ({Note note, String title, String snippet, String subfolder});

/// The documents (kind `document`) under [folder], by folder then title.
List<DocEntry> documentsIn(Workspace ws, String folder) {
  final out = <DocEntry>[];
  for (final n in ws.notes.values) {
    if (n.kind != NoteKind.document || !n.path.startsWith('$folder/')) continue;
    final below = p.posix.dirname(n.path.substring(folder.length + 1));
    out.add((
      note: n,
      title: n.h1 ?? p.posix.basenameWithoutExtension(n.path),
      snippet: _snippet(n),
      subfolder: below == '.' ? '' : below,
    ));
  }
  out.sort((a, b) {
    final c = a.subfolder.compareTo(b.subfolder);
    return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return out;
}

/// The first line of prose: not frontmatter, a heading, a list marker's bullet or an embed.
String _snippet(Note n) {
  final lines = n.text.replaceAll('\r\n', '\n').split('\n');
  for (var k = n.frontmatterEnd == null ? 0 : n.frontmatterEnd! + 1; k < lines.length; k++) {
    final l = lines[k].trim();
    if (l.isEmpty || l.startsWith('#') || l.startsWith('![[') || l.startsWith('---') || l.startsWith('|')) continue;
    return l
        .replaceAllMapped(RegExp(r'\[\[(?:[^\]|]*\|)?([^\]]*)\]\]'), (m) => m[1]!)
        .replaceAll(RegExp(r'[*_`>]|^[-+]\s+'), '')
        .trim();
  }
  return '';
}

/// A filterable list of documents (PRD: Resources). A team's page groups the team's own documents and each
/// project's; a project's tab lists its own. Click or Enter opens a document in the editor.
class ResourcesView extends StatefulWidget {
  /// Creates the list.
  const ResourcesView({
    super.key,
    required this.controller,
    required this.nav,
    required this.groups,
    required this.createFolder,
    this.title,
    this.subtitle,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// What to list.
  final List<DocGroup> groups;

  /// Where "New document" puts a document: a `Resources` folder.
  final String createFolder;

  /// A page title, or null when the list sits under a project's tabs.
  final String? title;

  /// Under the title.
  final String? subtitle;

  @override
  State<ResourcesView> createState() => _ResourcesViewState();
}

class _ResourcesViewState extends State<ResourcesView> {
  final _filter = TextEditingController();
  var _sel = 0;
  ShellScope? _scope;
  final _keys = <String, GlobalKey>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ShellScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.keys.value = _onKey);
  }

  @override
  void dispose() {
    if (_scope?.keys.value == _onKey) _scope?.keys.value = null;
    _filter.dispose();
    super.dispose();
  }

  List<(DocGroup, List<DocEntry>)> _data() {
    final ws = widget.controller.workspace;
    if (ws == null) return const [];
    final q = _filter.text.trim().toLowerCase();
    return [
      for (final g in widget.groups)
        (
          g,
          [
            for (final d in documentsIn(ws, g.folder))
              if (q.isEmpty || '${d.title} ${d.snippet} ${d.note.path}'.toLowerCase().contains(q)) d,
          ],
        ),
    ];
  }

  List<DocEntry> get _flat => [for (final (_, docs) in _data()) ...docs];

  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final flat = _flat;
    if (flat.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.arrowDown) {
      _move(1, flat);
    } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
      _move(-1, flat);
    } else if (key == LogicalKeyboardKey.enter) {
      widget.nav.go(DocTarget(flat[_sel.clamp(0, flat.length - 1)].note.path));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _move(int delta, List<DocEntry> flat) {
    setState(() => _sel = (_sel + delta).clamp(0, flat.length - 1));
    final ctx = _keys[flat[_sel].note.path]?.currentContext;
    if (ctx != null) Scrollable.ensureVisible(ctx, alignment: .5);
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ws = widget.controller.workspace;
        if (ws == null) return const SizedBox.shrink();
        final data = _data();
        final total = data.fold<int>(0, (n, g) => n + g.$2.length);
        final all = widget.groups.fold<int>(0, (n, g) => n + documentsIn(ws, g.folder).length);
        final commands = ShellCommands.of(context);
        // On a team's page the button is in the header; on a project's tab it is in the tab bar, and here only as the
        // call to action of an empty list.
        final newDoc = TButton(
          'New document',
          kind: ButtonKind.primary,
          onPressed: ws.info.writable ? () => commands?.newDocument(folder: widget.createFolder) : null,
        );
        var index = 0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.title != null) PageHeader(title: widget.title!, subtitle: widget.subtitle, actions: [newDoc]),
            FilterRow(
              filter: TInput(
                key: const ValueKey('resources-filter'),
                controller: _filter,
                placeholder: 'Filter documents',
                onChanged: (_) => setState(() => _sel = 0),
              ),
              trailing: TText('$total of $all', kind: TextKind.small),
            ),
            const TDivider(),
            Expanded(
              child: all == 0
                  ? TEmptyState(
                      glyph: DocGlyph(color: t.textFaint, size: 32),
                      title: 'No documents yet',
                      message: 'Documents are Markdown notes: research, designs, decisions. Everything you write here is a plain .md file in your vault.',
                      action: ws.info.writable && widget.createFolder.isNotEmpty ? newDoc : null,
                    )
                  : total == 0
                  ? const Center(child: TText('No documents match', kind: TextKind.dim))
                  : ListView(
                      key: const ValueKey('resources-list'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TickityThemeTokens.s4,
                        vertical: TickityThemeTokens.s3,
                      ),
                      children: [
                        for (final (g, docs) in data)
                          if (docs.isNotEmpty || (widget.groups.length == 1)) ...[
                            if (g.label.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  TickityThemeTokens.s4,
                                  TickityThemeTokens.s4,
                                  TickityThemeTokens.s4,
                                  TickityThemeTokens.s2,
                                ),
                                child: Text(
                                  g.label,
                                  style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textFaint),
                                ),
                              ),
                            for (final d in docs)
                              _DocRow(
                                key: _keys.putIfAbsent(d.note.path, GlobalKey.new),
                                doc: d,
                                selected: index++ == _sel,
                                onOpen: () => widget.nav.go(DocTarget(d.note.path)),
                              ),
                          ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _DocRow extends StatefulWidget {
  const _DocRow({super.key, required this.doc, required this.selected, required this.onOpen});
  final DocEntry doc;
  final bool selected;
  final VoidCallback onOpen;

  @override
  State<_DocRow> createState() => _DocRowState();
}

class _DocRowState extends State<_DocRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final d = widget.doc;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('doc-${d.note.path}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: widget.selected ? t.selected : (_hover ? t.hover : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              DocGlyph(color: widget.selected ? t.accent : t.textFaint),
              const SizedBox(width: TickityThemeTokens.s4),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TText(d.title),
                    if (d.snippet.isNotEmpty) TText(d.snippet, kind: TextKind.small),
                  ],
                ),
              ),
              if (d.subfolder.isNotEmpty) TChip(d.subfolder),
            ],
          ),
        ),
      ),
    );
  }
}
