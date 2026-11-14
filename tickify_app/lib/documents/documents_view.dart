import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';

/// One heading and the folder whose documents it lists.
class DocGroup {
  /// Creates a group: documents under [folder], listed under [label] (empty: no heading).
  const DocGroup(this.label, this.folder);

  /// The heading.
  final String label;

  /// Workspace-relative folder.
  final String folder;
}

/// A document in a list: its note, name, dates, and the path below its group's folder.
typedef DocEntry = ({Note note, String name, String subfolder, DateTime? created, DateTime? updated});

/// The documents (kind `document`) under [folder], by folder then name. A document's name is its file's (its heading
/// follows it: renaming one renames the other). Dates come from the frontmatter (`created`, `updated`) when it has
/// them, else from the file in [root]: modified, and created (the file's birth time), never later than [now] (a
/// clock a little behind the file system's, or a fixed one in tests).
List<DocEntry> documentsIn(Workspace ws, String folder, {String? root, DateTime? now}) {
  DateTime? atMost(DateTime? d) => d == null || now == null || !d.isAfter(now) ? d : now;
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
      name: p.posix.basenameWithoutExtension(n.path),
      subfolder: below == '.' ? '' : below,
      created: parseDate(n.string('created')) ?? atMost(abs == null ? null : births[abs]),
      updated: parseDate(n.string('updated')) ?? atMost(modified),
    ));
  }
  out.sort((a, b) {
    final c = a.subfolder.compareTo(b.subfolder);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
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
/// project's; a project's tab lists its own. Click or Enter opens a document in the editor; its menu (right click,
/// Control-click, ⋯) renames it, shows it in its folder, copies a link to it, or moves it to the trash.
class DocumentsView extends StatefulWidget {
  /// Creates the list.
  const DocumentsView({
    super.key,
    required this.repository,
    required this.nav,
    required this.groups,
    required this.createFolder,
    this.title,
    this.subtitle,
  });

  /// The workspace.
  final WorkspaceRepository repository;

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
  State<DocumentsView> createState() => _DocumentsViewState();
}

class _DocumentsViewState extends State<DocumentsView> {
  var _sel = 0;
  String? _renaming; // the document whose name is being typed
  String? _error; // why the last name was refused
  MainViewKeys? _scope;
  final _keys = <String, GlobalKey>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.handler.value = _onKey);
  }

  @override
  void dispose() {
    if (_scope?.handler.value == _onKey) _scope?.handler.value = null;
    super.dispose();
  }

  List<(DocGroup, List<DocEntry>)> _data() {
    final ws = widget.repository.workspace;
    if (ws == null) return const [];
    final c = widget.repository;
    return [for (final g in widget.groups) (g, documentsIn(ws, g.folder, root: c.root, now: c.clock.now()))];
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

  /// Renames the document being renamed to [name]; false when refused (the field stays, saying why). A blank name
  /// changes nothing.
  Future<bool> _rename(String name) async {
    final from = _renaming;
    if (from == null || name.trim().isEmpty) {
      _cancelRename();
      return true;
    }
    final r = await widget.repository.apply(RenameDocument(from, name), announce: false);
    if (!mounted) return true;
    if (r is! Applied) {
      setState(() => _error = r is Rejected ? r.problem.message : 'The files changed meanwhile; try again');
      return false;
    }
    _cancelRename();
    return true;
  }

  void _cancelRename() {
    if (!mounted) return;
    setState(() {
      _renaming = null;
      _error = null;
    });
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
      listenable: widget.repository,
      builder: (context, _) {
        final ws = widget.repository.workspace;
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
                      key: const ValueKey('documents-empty'),
                      kind: SceneKind.documents,
                      title: 'No documents yet',
                      message: 'Research, designs, decisions: each document is a plain Markdown file in your vault.',
                      footer: ws.info.writable && widget.createFolder.isNotEmpty ? newDoc : null,
                    )
                  : ListView(
                      key: const ValueKey('documents-list'),
                      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s3),
                      children: [
                        const _Heads(),
                        for (final (g, docs) in data)
                          if (docs.isNotEmpty || (widget.groups.length == 1)) ...[
                            if (g.label.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  ThemeTokens.s4,
                                  ThemeTokens.s4,
                                  ThemeTokens.s4,
                                  ThemeTokens.s2,
                                ),
                                child: Text(
                                  g.label,
                                  style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textFaint),
                                ),
                              ),
                            for (final d in docs)
                              if (_renaming == d.note.path)
                                NameField(
                                  key: ValueKey('document-rename-${d.note.path}'),
                                  indent: 0,
                                  leading: DocGlyph(color: t.textFaint),
                                  initial: d.name,
                                  placeholder: 'Document name',
                                  error: _error,
                                  errorKey: 'documents-error',
                                  onSubmit: _rename,
                                  onCancel: _cancelRename,
                                )
                              else
                                _DocRow(
                                  key: _keys.putIfAbsent(d.note.path, GlobalKey.new),
                                  doc: d,
                                  root: widget.repository.root,
                                  now: widget.repository.clock.now(),
                                  selected: index++ == _sel,
                                  writable: ws.info.writable,
                                  onOpen: () => widget.nav.go(DocTarget(d.note.path)),
                                  onRename: () => setState(() {
                                    _renaming = d.note.path;
                                    _error = null;
                                  }),
                                  onDelete: () => widget.repository.apply(DeleteDocument(d.note.path)),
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
  const _DocRow({
    super.key,
    required this.doc,
    required this.root,
    required this.now,
    required this.selected,
    required this.writable,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });
  final DocEntry doc;
  final String? root;
  final DateTime now;
  final bool selected, writable;
  final VoidCallback onOpen, onRename, onDelete;

  @override
  State<_DocRow> createState() => _DocRowState();
}

class _DocRowState extends State<_DocRow> with RowMenuHost {
  var _hover = false;

  /// The row's menu: rename, show in its folder, copy a link, move to the trash. A read-only workspace's only shows and
  /// copies.
  List<MenuEntry> get _menuEntries {
    final d = widget.doc, root = widget.root;
    return [
      if (widget.writable) ...[
        MenuItem(
          'document-rename',
          'Rename',
          closingRowMenu(widget.onRename),
          leading: const MenuGlyph(MenuGlyphKind.rename),
        ),
        const MenuDivider(),
      ],
      if (root != null)
        MenuItem(
          'document-reveal',
          'Show in its folder',
          closingRowMenu(() => showInFolder(p.join(root, d.note.path))),
          leading: const MenuGlyph(MenuGlyphKind.reveal),
        ),
      MenuItem(
        'document-copy-link',
        'Copy link',
        closingRowMenu(() => copyText('[[${d.name}]]')),
        detail: '[[${d.name}]]',
        leading: const MenuGlyph(MenuGlyphKind.link),
      ),
      if (widget.writable) ...[
        const MenuDivider(),
        MenuItem(
          'document-delete',
          'Move to trash',
          closingRowMenu(widget.onDelete),
          detail: '⌘Z undoes',
          leading: const MenuGlyph(MenuGlyphKind.trash),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final d = widget.doc;
    final actions = _hover || rowMenuShowing;
    return withRowMenu(
      id: 'documents-menu',
      width: 240,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: ValueKey('doc-${d.note.path}'),
          behavior: HitTestBehavior.opaque,
          onTapUp: (e) {
            // Control-click is the Mac's other right click.
            if (HardwareKeyboard.instance.isControlPressed) {
              showRowMenu(rowMenuAt(e.globalPosition), _menuEntries);
            } else {
              widget.onOpen();
            }
          },
          onSecondaryTapUp: (e) => showRowMenu(rowMenuAt(e.globalPosition), _menuEntries),
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
            decoration: BoxDecoration(
              color: widget.selected ? t.selected : (actions ? t.hover : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              children: [
                DocGlyph(color: widget.selected ? t.accent : t.textFaint),
                const SizedBox(width: ThemeTokens.s4),
                // The name takes the free space, so the dates line up under their headings on every row.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: TText(d.name)),
                      if (d.subfolder.isNotEmpty) ...[const SizedBox(width: ThemeTokens.s3), TChip(d.subfolder)],
                    ],
                  ),
                ),
                AnimatedOpacity(
                  duration: ThemeTokens.quick,
                  opacity: actions ? 1 : 0,
                  child: Builder(
                    builder: (context) => RowButton(
                      key: ValueKey('document-more-${d.note.path}'),
                      glyph: '⋯',
                      tooltip: 'More: rename, show in its folder, copy link, move to trash',
                      onTap: () => showRowMenu(rowMenuUnder(context), _menuEntries),
                    ),
                  ),
                ),
                _DateCell(key: ValueKey('created-${d.note.path}'), text: shortDate(d.created, widget.now)),
                _DateCell(key: ValueKey('updated-${d.note.path}'), text: relativeDate(d.updated, widget.now)),
              ],
            ),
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
        ThemeTokens.s4 + 16 + ThemeTokens.s4,
        ThemeTokens.s1,
        ThemeTokens.s4,
        ThemeTokens.s2,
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
