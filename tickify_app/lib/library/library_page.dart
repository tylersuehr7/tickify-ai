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
import '../projects/status_glyphs.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'document_columns.dart';
import 'document_entries.dart';
import 'library_rules.dart';
import 'library_view_model.dart';

part 'library_glyphs.dart';
part 'library_rows.dart';
part 'library_sections.dart';

/// A Library (format/v2.md F-33). Without a pod it is the combined one: every library in the workspace, each a section
/// under its owner's heading (Workspace, then each pod with its projects' below it), so everything written down is
/// in one place and a change is made in the library its row is in. A pod's or a project's with nothing in it has no
/// section (its first document is made in its own Library). With a pod, or a project's view model, it is that one
/// library alone. A tree with each document's status (a button that changes it), version and dates: click a
/// folder or a heading to open it, a document to write in it; New document and New folder make one in the section
/// the cursor is in (the workspace's at first) or, from a row's menu or a heading's +, right there; ⋯ (or a right
/// click) sets the status, makes a new version, renames or moves to the trash, which ⌘Z takes back. A drag moves a
/// document or folder into a folder or onto a heading, another library's too. J/K or the arrows move through the
/// rows, ← and → fold and unfold, Enter opens.
class LibraryPage extends StatefulWidget {
  /// Creates the page: the combined Library, or with [pod] that pod's. With [viewModel] it shows that Library
  /// (a project's) under its page's tabs, without a header of its own: the tab bar has its buttons.
  const LibraryPage({super.key, required this.repository, required this.nav, this.pod, this.viewModel});

  /// The Library shown under a page's tabs (a project's), made and kept by that page.
  final LibraryViewModel? viewModel;

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The pod whose Library it is (its key); null for the combined one.
  final String? pod;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  LibraryViewModel? _own; // made here when no page passes one
  LibraryViewModel get _vm => widget.viewModel ?? (_own ??= _make());

  LibraryViewModel _make() => LibraryViewModel(repository: widget.repository, nav: widget.nav, pod: widget.pod);
  final _menu = OverlayPortalController(); // right click on empty space: make something
  var _menuAt = Rect.zero;
  FocusNode? _returnFocus;
  final _scroll = ScrollController();
  MainViewKeys? _keys;
  LibraryViewModel? _watched;
  String? _shown; // the row last scrolled to: the cursor's, or the field's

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Under a page's tabs that page has the keys.
    if (widget.viewModel != null) return;
    _keys = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _keys?.handler.value = _onKey);
  }

  @override
  void didUpdateWidget(LibraryPage old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav || old.pod != widget.pod) {
      _own?.dispose();
      _own = null;
    }
  }

  @override
  void dispose() {
    if (_keys?.handler.value == _onKey) _keys?.handler.value = null;
    _watched?.removeListener(_follow);
    _own?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// J/K and the arrows move through the rows, ← and → fold and unfold, Enter opens. Not while a name is typed.
  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final vm = _vm;
    if (vm.draft != null || vm.renaming != null || vm.rows.isEmpty) return KeyEventResult.ignored;
    switch (key) {
      case LogicalKeyboardKey.keyJ || LogicalKeyboardKey.arrowDown:
        vm.moveCursor(1);
      case LogicalKeyboardKey.keyK || LogicalKeyboardKey.arrowUp:
        vm.moveCursor(-1);
      case LogicalKeyboardKey.arrowRight:
        vm.unfold();
      case LogicalKeyboardKey.arrowLeft:
        vm.fold();
      case LogicalKeyboardKey.enter when vm.cursor != null:
        vm.activate();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Keeps the cursor's row, or the field a new thing is named in, on screen.
  void _follow() {
    final vm = _vm;
    final rows = vm.rows;
    final at = vm.draft != null ? rows.indexWhere((r) => r is DraftRow) : rows.indexWhere((r) => r.id == vm.cursor);
    final what = at < 0 ? null : (vm.draft != null ? 'draft ${vm.draft!.parent}' : vm.cursor);
    if (what == _shown) return;
    _shown = what;
    if (at < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      var top = ThemeTokens.s2;
      for (var k = 0; k < at; k++) {
        top += _extentOf(rows[k], first: k == 0);
      }
      final bottom = top + _extentOf(rows[at], first: at == 0);
      final p = _scroll.position;
      final to = top < p.pixels
          ? top - ThemeTokens.s2
          : bottom > p.pixels + p.viewportDimension
          ? bottom + ThemeTokens.s2 - p.viewportDimension
          : null;
      if (to != null) _scroll.jumpTo(to.clamp(p.minScrollExtent, p.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(_watched, _vm)) {
      _watched?.removeListener(_follow);
      _watched = _vm..addListener(_follow);
    }
    return ListenableBuilder(
      listenable: Listenable.merge([widget.repository, _vm]),
      builder: (context, _) {
        final ws = widget.repository.workspace;
        final vm = _vm;
        final combined = vm.combined;
        final totals = libraryTotals(vm.sections);
        final rows = vm.rows;
        final writable = vm.writable;
        final podName = widget.pod == null ? null : ws?.pod(widget.pod!)?.name;
        final project = vm.project == null ? null : ws?.project(vm.project!);
        final owner = podName ?? project?.title;
        final embedded = widget.viewModel != null;
        final now = widget.repository.clock.now();
        // Each document's status, version and dates.
        final facts = ws == null
            ? const <String, DocEntry>{}
            : {
                for (final d
                    in combined
                        ? libraryDocuments(ws, root: widget.repository.root, now: now)
                        : documentsIn(ws, vm.root, root: widget.repository.root, now: now))
                  d.note.path: d,
              };
        // In the header, and again as the empty Library's call to action. They make things in the library the
        // cursor is in (the workspace's at first); the field shows where.
        TButton newFolder(String key) => TButton(
          'New folder',
          key: ValueKey(key),
          onPressed: writable ? () => vm.startNew(vm.newTarget, folder: true) : null,
        );
        TButton newDoc(String key) => TButton(
          'New document',
          key: ValueKey(key),
          kind: ButtonKind.primary,
          onPressed: writable ? () => vm.startNew(vm.newTarget, folder: false) : null,
        );
        final (:documents, :folders) = totals;
        final empty = vm.isEmpty && vm.draft == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!embedded) ...[
              PageHeader(
                title: 'Library',
                subtitle: [
                  ?podName,
                  '$documents ${documents == 1 ? 'document' : 'documents'}',
                  if (folders > 0) '$folders ${folders == 1 ? 'folder' : 'folders'}',
                ].join(' · '),
                actions: [
                  // Whose libraries show below the workspace's: the pods', and under them their projects'.
                  if (combined && vm.hasPodSections)
                    TFilterChip(
                      key: const ValueKey('library-show-pods'),
                      label: 'Pods',
                      active: vm.showPods,
                      onTap: () => vm.setShowPods(!vm.showPods),
                    ),
                  if (combined && vm.hasProjectSections && vm.showPods)
                    TFilterChip(
                      key: const ValueKey('library-show-projects'),
                      label: 'Projects',
                      active: vm.showProjects,
                      onTap: () => vm.setShowProjects(!vm.showProjects),
                    ),
                  newFolder('library-new-folder'),
                  newDoc('library-new-document'),
                ],
              ),
              const TDivider(),
            ],
            if (!empty) const DocumentColumnHeads(name: 'Name', nameStart: _nameStart),
            Expanded(
              child: empty
                  ? EmptyScene(
                      key: const ValueKey('library-empty'),
                      kind: SceneKind.documents,
                      title: owner == null ? 'Your library is empty' : '$owner\'s library is empty',
                      message: project != null
                          ? 'Specs, decisions, research, notes: the project\'s documents.'
                          : podName == null
                          ? 'Specs, decisions, research, notes: the workspace\'s documents, and every pod\'s.'
                          : 'Specs, decisions, research, notes: the pod\'s documents.',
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
                  // Empty space takes a drop to the top of the one Library; with several, a heading does.
                  : DragTarget<String>(
                      key: const ValueKey('library-drop-top'),
                      onWillAcceptWithDetails: (d) => writable && !combined && canMoveInto(d.data, vm.root),
                      onAcceptWithDetails: (d) => unawaited(vm.move(d.data, vm.root)),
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
                            entries: _newEntriesIn(context, vm, vm.newTarget, (then) {
                              _hideMenu();
                              then();
                            }),
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onSecondaryTapUp: writable ? (d) => _showMenu(d.globalPosition) : null,
                            child: ListView.builder(
                              key: const ValueKey('library-tree'),
                              controller: _scroll,
                              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
                              itemCount: rows.length,
                              itemBuilder: (context, k) => switch (rows[k]) {
                                final EntryRow row => _EntryTile(
                                  key: ValueKey('library-${row.entry.path}'),
                                  vm: vm,
                                  row: row,
                                  doc: facts[row.entry.path],
                                ),
                                final SectionRow row => _SectionTile(
                                  key: ValueKey('library-section-${row.section.root}'),
                                  vm: vm,
                                  row: row,
                                  first: k == 0,
                                ),
                                final EmptyRow row => _EmptyTile(
                                  key: ValueKey('library-nothing-${row.section.root}'),
                                  vm: vm,
                                  row: row,
                                ),
                                DraftRow(:final draft, :final depth) => NameField(
                                  key: ValueKey('library-draft-${draft.parent}'),
                                  indent: _indentFor(depth) + 16 + ThemeTokens.s2,
                                  leading: draft.folder
                                      ? FolderGlyph(color: TickifyTheme.of(context).textDim)
                                      : DocGlyph(color: TickifyTheme.of(context).textFaint),
                                  errorKey: 'library-error',
                                  initial: '',
                                  placeholder: draft.folder ? 'Folder name' : 'Document title',
                                  error: vm.error,
                                  onSubmit: vm.commit,
                                  onCancel: vm.cancel,
                                ),
                              },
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

/// The menu entries that make something in [folder]: a document, one from a template, a folder. [closing] closes
/// the menu, then does what the entry does.
List<MenuEntry> _newEntriesIn(
  BuildContext context,
  LibraryViewModel vm,
  String folder,
  void Function(VoidCallback then) closing,
) => [
  MenuItem(
    'library-new-document-in',
    'New document',
    () => closing(() => vm.startNew(folder, folder: false)),
    leading: const MenuGlyph(MenuGlyphKind.newDocument),
  ),
  if (ShellCommands.of(context) case final commands? when vm.hasTemplates)
    MenuItem(
      'library-new-from-template-in',
      'New from template…',
      () => closing(() => commands.newDocument(folder: folder)),
      leading: const MenuGlyph(MenuGlyphKind.newDocument),
    ),
  MenuItem(
    'library-new-folder-in',
    'New folder',
    () => closing(() => vm.startNew(folder, folder: true)),
    leading: const MenuGlyph(MenuGlyphKind.newFolder),
  ),
];

/// How far each level is indented.
const _indent = 20.0;

/// A row's height; a section's heading has [_sectionGap] above it (but the first), a hairline across its middle.
const _rowHeight = 36.0, _sectionGap = ThemeTokens.s3 + 1 + ThemeTokens.s3;

/// How tall [row] is in the list.
double _extentOf(LibraryRow row, {required bool first}) =>
    _rowHeight + (row is SectionRow && row.depth == 0 && !first ? _sectionGap : 0);

/// Where a row's name starts, past its padding, chevron and glyph.
const _nameStart = ThemeTokens.s4 + 16 + ThemeTokens.s2 + 16 + ThemeTokens.s3;

/// The indent of a row [depth] levels in, no deeper than 12 levels' worth (a very deep tree stays readable).
double _indentFor(int depth) => math.min(depth, 12) * _indent;
