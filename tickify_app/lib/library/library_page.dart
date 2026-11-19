import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../documents/document_rules.dart';
import '../documents/document_status.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'document_columns.dart';
import 'document_entries.dart';
import 'library_rules.dart';
import 'library_view_model.dart';

part 'library_rows.dart';

/// A Library (format/v1.md F-37): the workspace's own documents in `_Library/`, a team's in `<Team>/_Library/`, or a
/// project's in `<project>/_Library/` (its Library tab), in folders the owner makes. A tree with each document's status (a button that changes it), version and dates: click
/// a folder to open it, a document to write in it; New document and New folder make one at the top or, from a
/// folder's +, inside it; ⋯ (or a right click) sets the status, makes a new version, renames or moves to the trash,
/// which ⌘Z takes back. A team's or project's documents still in its old `Resources/` are offered a move in.
class LibraryPage extends StatefulWidget {
  /// Creates the page: the workspace's Library, or with [team] that team's. With [viewModel] it shows that Library
  /// (a project's) under its page's tabs, without a header of its own: the tab bar has its buttons.
  const LibraryPage({super.key, required this.repository, required this.nav, this.team, this.viewModel});

  /// The Library shown under a page's tabs (a project's), made and kept by that page.
  final LibraryViewModel? viewModel;

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The team whose Library it is (its key); null for the workspace's.
  final String? team;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  LibraryViewModel? _own; // made here when no page passes one
  LibraryViewModel get _vm => widget.viewModel ?? (_own ??= _make());

  LibraryViewModel _make() => LibraryViewModel(repository: widget.repository, nav: widget.nav, team: widget.team);
  final _menu = OverlayPortalController(); // right click on empty space: make something at the top
  var _menuAt = Rect.zero;
  FocusNode? _returnFocus;

  void _showMenu(Offset global) {
    _returnFocus = FocusManager.instance.primaryFocus;
    setState(() => _menuAt = Rect.fromLTWH(global.dx, global.dy, 1, 1));
    _menu.show();
  }

  void _hideMenu() {
    _menu.hide();
    final back = _returnFocus;
    _returnFocus = null;
    if (back != null && back.context != null) back.requestFocus();
  }

  @override
  void didUpdateWidget(LibraryPage old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav || old.team != widget.team) {
      _own?.dispose();
      _own = null;
    }
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.repository, _vm]),
      builder: (context, _) {
        final ws = widget.repository.workspace;
        final root = _vm.root;
        final tree = _vm.tree;
        final docs = documentCount(tree);
        final rows = _vm.rows;
        final writable = _vm.writable;
        final teamName = widget.team == null ? null : ws?.team(widget.team!)?.name;
        final project = _vm.project == null ? null : ws?.project(_vm.project!);
        final owner = teamName ?? project?.title; // whose documents still in Resources/ are offered a move in
        final embedded = widget.viewModel != null;
        // Each document's status, version and dates.
        final facts = ws == null
            ? const <String, DocEntry>{}
            : {
                for (final d in documentsIn(ws, root, root: widget.repository.root, now: widget.repository.clock.now()))
                  d.note.path: d,
              };
        // In the header, and again as the empty Library's call to action.
        TButton newFolder(String key) => TButton(
          'New folder',
          key: ValueKey(key),
          onPressed: writable ? () => _vm.startNew(root, folder: true) : null,
        );
        TButton newDoc(String key) => TButton(
          'New document',
          key: ValueKey(key),
          kind: ButtonKind.primary,
          onPressed: writable ? () => _vm.startNew(root, folder: false) : null,
        );
        final folders = _folderCount(tree);
        final inResources = _vm.documentsInResources;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!embedded) ...[
              PageHeader(
                title: 'Library',
                subtitle: [
                  ?teamName,
                  '$docs ${docs == 1 ? 'document' : 'documents'}',
                  if (folders > 0) '$folders ${folders == 1 ? 'folder' : 'folders'}',
                ].join(' · '),
                actions: [newFolder('library-new-folder'), newDoc('library-new-document')],
              ),
              const TDivider(),
            ],
            if (inResources > 0 && owner != null)
              _ResourcesNotice(
                key: const ValueKey('library-resources'),
                count: inResources,
                team: owner,
                error: _vm.resourcesError,
                onMove: writable ? _vm.moveResourcesIn : null,
              ),
            if (rows.isNotEmpty) const DocumentColumnHeads(name: 'Name', nameStart: _nameStart),
            Expanded(
              child: rows.isEmpty
                  ? EmptyScene(
                      key: const ValueKey('library-empty'),
                      kind: SceneKind.documents,
                      title: owner == null ? 'Your library is empty' : '$owner\'s library is empty',
                      message: project != null
                          ? 'Specs, decisions, research, notes: the project\'s documents.'
                          : teamName == null
                          ? 'Notes, references, anything that is not one team\'s.'
                          : 'Specs, decisions, research, notes: the team\'s documents.',
                      footer: writable
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                newFolder('library-empty-new-folder'),
                                const SizedBox(width: ThemeTokens.s3),
                                newDoc('library-empty-new-document'),
                              ],
                            )
                          : null,
                    )
                  // Empty space takes a drop to the top of the Library.
                  : DragTarget<String>(
                      key: const ValueKey('library-drop-top'),
                      onWillAcceptWithDetails: (d) => writable && canMoveInto(d.data, root),
                      onAcceptWithDetails: (d) => unawaited(_vm.move(d.data, root)),
                      builder: (context, candidates, _) => DecoratedBox(
                        decoration: BoxDecoration(
                          color: candidates.isEmpty ? null : TickifyTheme.of(context).accent.withValues(alpha: .04),
                        ),
                        child: OverlayPortal(
                          controller: _menu,
                          overlayChildBuilder: (_) => PopoverMenu(
                            id: 'library-menu',
                            anchor: _menuAt,
                            width: 210,
                            onClose: _hideMenu,
                            entries: [
                              MenuItem('library-new-document-in', 'New document', () {
                                _hideMenu();
                                _vm.startNew(root, folder: false);
                              }, leading: const MenuGlyph(MenuGlyphKind.newDocument)),
                              if (ShellCommands.of(context) case final commands? when _vm.hasTemplates)
                                MenuItem('library-new-from-template-in', 'New from template…', () {
                                  _hideMenu();
                                  commands.newDocument(folder: root);
                                }, leading: const MenuGlyph(MenuGlyphKind.newDocument)),
                              MenuItem('library-new-folder-in', 'New folder', () {
                                _hideMenu();
                                _vm.startNew(root, folder: true);
                              }, leading: const MenuGlyph(MenuGlyphKind.newFolder)),
                            ],
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onSecondaryTapUp: writable ? (d) => _showMenu(d.globalPosition) : null,
                            child: ListView(
                              key: const ValueKey('library-tree'),
                              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
                              children: [
                                for (final row in rows)
                                  switch (row) {
                                    EntryRow(:final entry) => _EntryTile(
                                      key: ValueKey('library-${entry.path}'),
                                      vm: _vm,
                                      row: row,
                                      doc: facts[entry.path],
                                    ),
                                    DraftRow(:final draft) => NameField(
                                      key: ValueKey('library-draft-${draft.parent}'),
                                      indent: _indentFor(row.depth) + 16 + ThemeTokens.s2,
                                      leading: draft.folder
                                          ? FolderGlyph(color: TickifyTheme.of(context).textDim)
                                          : DocGlyph(color: TickifyTheme.of(context).textFaint),
                                      errorKey: 'library-error',
                                      initial: '',
                                      placeholder: draft.folder ? 'Folder name' : 'Document title',
                                      error: _vm.error,
                                      onSubmit: _vm.commit,
                                      onCancel: _vm.cancel,
                                    ),
                                  },
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

int _folderCount(LibraryEntry folder) => folder.children.fold(0, (n, e) => n + (e.folder ? 1 + _folderCount(e) : 0));

/// How far each level is indented.
const _indent = 20.0;

/// Where a row's name starts, past its padding, chevron and glyph.
const _nameStart = ThemeTokens.s4 + 16 + ThemeTokens.s2 + 16 + ThemeTokens.s3;

/// A team's documents still in its `Resources/`, where they were kept before it had a Library: how many, and a
/// button that moves them all in (links follow; ⌘Z undoes).
class _ResourcesNotice extends StatelessWidget {
  const _ResourcesNotice({super.key, required this.count, required this.team, required this.onMove, this.error});
  final int count;
  final String team;
  final Future<void> Function()? onMove;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s4, ThemeTokens.s6, 0),
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s4, ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s3),
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: .06),
        border: Border.all(color: t.accent.withValues(alpha: .28)),
        borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
      ),
      child: Row(
        children: [
          FolderGlyph(color: t.accent),
          const SizedBox(width: ThemeTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$count ${count == 1 ? 'document is' : 'documents are'} still in Resources',
                  style: t.body.copyWith(fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  error ??
                      'Where $team kept documents before it had a Library. Move them in, folders and all; links '
                          'follow.',
                  key: error == null ? null : const ValueKey('library-resources-error'),
                  style: t.small.copyWith(color: error == null ? t.textDim : t.warning),
                ),
              ],
            ),
          ),
          const SizedBox(width: ThemeTokens.s4),
          TButton(
            'Move into Library',
            key: const ValueKey('library-resources-move'),
            onPressed: onMove == null ? null : () => unawaited(onMove!()),
          ),
        ],
      ),
    );
  }
}

/// A folder: a tab and a body, drawn open when its contents show.
class FolderGlyph extends StatelessWidget {
  /// Creates the glyph.
  const FolderGlyph({super.key, required this.color, this.open = false, this.size = 16});

  /// Stroke color.
  final Color color;

  /// Whether it is drawn open.
  final bool open;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FolderPainter(color, open)),
  );
}

class _FolderPainter extends CustomPainter {
  _FolderPainter(this.color, this.open);
  final Color color;
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final back = Path()
      ..moveTo(1.5, w * .82)
      ..lineTo(1.5, w * .2)
      ..lineTo(w * .38, w * .2)
      ..lineTo(w * .48, w * .32)
      ..lineTo(w - 1.5, w * .32)
      ..lineTo(w - 1.5, w * .82)
      ..close();
    canvas.drawPath(back, stroke);
    if (open) {
      // The front flap, tipped forward.
      canvas.drawPath(
        Path()
          ..moveTo(1.5, w * .82)
          ..lineTo(w * .2, w * .46)
          ..lineTo(w, w * .46)
          ..lineTo(w - 1.5, w * .82),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.color != color || old.open != open;
}

/// A chevron: right when closed, down when open.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.open, required this.color});
  final bool open;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .25 : 0,
    duration: ThemeTokens.quick,
    child: SizedBox.square(dimension: 16, child: CustomPaint(painter: _ChevronPainter(color))),
  );
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawPath(
      Path()
        ..moveTo(w * .4, w * .28)
        ..lineTo(w * .64, w * .5)
        ..lineTo(w * .4, w * .72),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}

/// The indent of a row [depth] levels in, no deeper than 12 levels' worth (a very deep tree stays readable).
double _indentFor(int depth) => math.min(depth, 12) * _indent;
