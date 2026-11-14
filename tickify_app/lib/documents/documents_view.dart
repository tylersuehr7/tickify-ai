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
import 'document_rules.dart';
import 'document_status.dart';

part 'documents_rows.dart';

/// One heading and the folder whose documents it lists.
class DocGroup {
  /// Creates a group: documents under [folder], listed under [label] (empty: no heading).
  const DocGroup(this.label, this.folder);

  /// The heading.
  final String label;

  /// Workspace-relative folder.
  final String folder;
}

/// A document in a list: its note, name, status (a team's documents have one, F-39), dates, and the path below its
/// group's folder.
typedef DocEntry = ({
  Note note,
  String name,
  String? status,
  String? version, // a team document's (F-40)
  String? supersededBy, // the newer version's number, when one supersedes it
  String subfolder,
  DateTime? created,
  DateTime? updated,
});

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
  final superseded = supersededDocuments(ws);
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
    final team = documentTeam(ws, n);
    out.add((
      note: n,
      name: p.posix.basenameWithoutExtension(n.path),
      status: team == null ? null : documentStatus(team, n),
      version: team == null ? null : documentVersion(n),
      supersededBy: switch (superseded[n.path]) {
        final newer? => documentVersion(newer),
        null => null,
      },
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

  /// The status shown (null: all), remembered per list.
  String get _filterKey => 'documents-status:${widget.createFolder}';
  String? get _filter => widget.nav.memory.pageTabs[_filterKey];

  void _setFilter(String? status) => setState(() {
    status == null ? widget.nav.memory.pageTabs.remove(_filterKey) : widget.nav.memory.pageTabs[_filterKey] = status;
    _sel = 0;
  });

  /// The team whose documents these are, if any (the Library's have no status).
  Team? _team(Workspace ws) {
    for (final g in widget.groups) {
      for (final t in ws.teams.values) {
        if (g.folder.startsWith('${t.folder}/')) return t;
      }
    }
    return null;
  }

  /// Every group's documents; with [filtered], only those in the status shown.
  List<(DocGroup, List<DocEntry>)> _data({bool filtered = true}) {
    final ws = widget.repository.workspace;
    if (ws == null) return const [];
    final c = widget.repository;
    final only = filtered ? _filter : null;
    return [
      for (final g in widget.groups)
        (
          g,
          [
            for (final d in documentsIn(ws, g.folder, root: c.root, now: c.clock.now()))
              if (only == null || d.status == only) d,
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
        final everything = _data(filtered: false);
        final all = everything.fold<int>(0, (n, g) => n + g.$2.length);
        final team = _team(ws);
        // A status no longer in the team's list shows nothing; show everything instead.
        if (_filter != null && team != null && !team.documentStatuses.contains(_filter)) {
          widget.nav.memory.pageTabs.remove(_filterKey);
        }
        final data = _data();
        final shown = data.fold<int>(0, (n, g) => n + g.$2.length);
        final counts = <String, int>{};
        for (final (_, docs) in everything) {
          for (final d in docs) {
            if (d.status != null) counts[d.status!] = (counts[d.status!] ?? 0) + 1;
          }
        }
        final filters = team == null ? const <String>[] : team.documentStatuses;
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
                        if (filters.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(ThemeTokens.s4, 0, ThemeTokens.s4, ThemeTokens.s3),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TPillTabs(
                                key: const ValueKey('documents-filter'),
                                tabs: [
                                  TTab('All', count: all),
                                  for (final s in filters) TTab(s, count: counts[s] ?? 0),
                                ],
                                selected: _filter == null ? 0 : filters.indexOf(_filter!) + 1,
                                onSelect: (k) => _setFilter(k == 0 ? null : filters[k - 1]),
                              ),
                            ),
                          ),
                        _Heads(status: team != null),
                        if (shown == 0)
                          Padding(
                            key: const ValueKey('documents-none-in-status'),
                            padding: const EdgeInsets.all(ThemeTokens.s4),
                            child: Text('No $_filter documents.', style: t.dim),
                          ),
                        for (final (g, docs) in data)
                          if (docs.isNotEmpty || (widget.groups.length == 1 && shown > 0)) ...[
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
                                  onStatus: ws.info.writable && d.status != null && d.supersededBy == null
                                      ? () => commands?.pick(documentStatusSpec(widget.repository, d.note.path))
                                      : null,
                                  versions: team != null,
                                  onNewVersion: ws.info.writable && canSupersede(ws, d.note.path)
                                      ? () => commands?.pick(
                                          documentVersionSpec(
                                            widget.repository,
                                            d.note.path,
                                            apply: ({required major}) =>
                                                widget.repository.apply(NewDocumentVersion(d.note.path, major: major)),
                                          ),
                                        )
                                      : null,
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
