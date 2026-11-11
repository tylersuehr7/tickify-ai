import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/dates.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'empty_scene.dart';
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

/// A document in a list: its note, title, dates, and the path below its group's folder.
typedef DocEntry = ({Note note, String title, String subfolder, DateTime? created, DateTime? updated});

/// The documents (kind `document`) under [folder], by folder then title. Dates come from the frontmatter (`created`,
/// `updated`) when it has them, else from the file in [root]: modified, and created (the file's birth time).
List<DocEntry> documentsIn(Workspace ws, String folder, {String? root}) {
  final notes = [
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.document && n.path.startsWith('$folder/')) n,
  ];
  final births = root == null
      ? const <String, DateTime>{}
      : fileBirthTimes([
          for (final n in notes)
            if (n.string('created') == null) p.join(root, n.path),
        ]);
  final out = <DocEntry>[];
  for (final n in notes) {
    final below = p.posix.dirname(n.path.substring(folder.length + 1));
    final abs = root == null ? null : p.join(root, n.path);
    DateTime? modified;
    if (abs != null && n.string('updated') == null) {
      try {
        modified = File(abs).statSync().modified;
      } on Object {
        modified = null;
      }
    }
    out.add((
      note: n,
      title: n.h1 ?? p.posix.basenameWithoutExtension(n.path),
      subfolder: below == '.' ? '' : below,
      created: parseDate(n.string('created')) ?? (abs == null ? null : births[abs]),
      updated: parseDate(n.string('updated')) ?? modified,
    ));
  }
  out.sort((a, b) {
    final c = a.subfolder.compareTo(b.subfolder);
    return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
  });
  return out;
}

final _births = <String, DateTime?>{};

/// When each file was created (macOS keeps a birth time; `dart:io` does not expose it, so one `stat -f %B` call
/// reads them all). Remembered per path: a file's birth time does not change.
Map<String, DateTime> fileBirthTimes(List<String> paths) {
  final missing = [
    for (final path in paths)
      if (!_births.containsKey(path)) path,
  ];
  if (missing.isNotEmpty && Platform.isMacOS) {
    try {
      final r = Process.runSync('stat', ['-f', '%B', ...missing]);
      final lines = '${r.stdout}'.trim().split('\n');
      for (final (k, path) in missing.indexed) {
        final secs = k < lines.length ? int.tryParse(lines[k].trim()) : null;
        _births[path] = secs == null || secs <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(secs * 1000);
      }
    } on Object {
      for (final path in missing) {
        _births[path] = null;
      }
    }
  }
  return {for (final path in paths) path: ?_births[path]};
}

/// A list of documents (PRD: Resources). A team's page groups the team's own documents and each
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
    super.dispose();
  }

  List<(DocGroup, List<DocEntry>)> _data() {
    final ws = widget.controller.workspace;
    if (ws == null) return const [];
    return [for (final g in widget.groups) (g, documentsIn(ws, g.folder, root: widget.controller.root))];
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
        final all = data.fold<int>(0, (n, g) => n + g.$2.length);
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
            if (widget.title != null) ...[
              PageHeader(
                title: widget.title!,
                subtitle: [?widget.subtitle, '$all ${all == 1 ? 'document' : 'documents'}'].join(' · '),
                actions: [newDoc],
              ),
              const TDivider(),
            ],
            Expanded(
              child: all == 0
                  ? EmptyScene(
                      key: const ValueKey('resources-empty'),
                      kind: SceneKind.documents,
                      title: 'No documents yet',
                      message: 'Research, designs, decisions: each document is a plain Markdown file in your vault.',
                      footer: ws.info.writable && widget.createFolder.isNotEmpty ? newDoc : null,
                    )
                  : ListView(
                      key: const ValueKey('resources-list'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TickityThemeTokens.s4,
                        vertical: TickityThemeTokens.s3,
                      ),
                      children: [
                        const _Heads(),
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
    final now = DateTime.now();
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
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: widget.selected ? t.selected : (_hover ? t.hover : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              DocGlyph(color: widget.selected ? t.accent : t.textFaint),
              const SizedBox(width: TickityThemeTokens.s4),
              // The title takes the free space, so the dates line up under their headings on every row.
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: TText(d.title)),
                    if (d.subfolder.isNotEmpty) ...[const SizedBox(width: TickityThemeTokens.s3), TChip(d.subfolder)],
                  ],
                ),
              ),
              _DateCell(key: ValueKey('created-${d.note.path}'), text: shortDate(d.created, now)),
              _DateCell(key: ValueKey('updated-${d.note.path}'), text: relativeDate(d.updated, now)),
            ],
          ),
        ),
      ),
    );
  }
}

const _dateWidth = 120.0;

/// The column headings over the documents.
class _Heads extends StatelessWidget {
  const _Heads();

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TickityThemeTokens.s4 + 16 + TickityThemeTokens.s4,
        TickityThemeTokens.s1,
        TickityThemeTokens.s4,
        TickityThemeTokens.s2,
      ),
      child: Row(
        children: [
          Expanded(child: Text('Document', style: style)),
          SizedBox(
            width: _dateWidth,
            child: Text('Created', textAlign: TextAlign.right, style: style),
          ),
          SizedBox(
            width: _dateWidth,
            child: Text('Updated', textAlign: TextAlign.right, style: style),
          ),
        ],
      ),
    );
  }
}

class _DateCell extends StatelessWidget {
  const _DateCell({super.key, required this.text});
  final String? text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox(
      width: _dateWidth,
      child: Text(
        text ?? '—',
        textAlign: TextAlign.right,
        style: t.small.copyWith(color: t.textDim, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}
