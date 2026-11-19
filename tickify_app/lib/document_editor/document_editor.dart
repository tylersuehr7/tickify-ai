import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/markdown/markdown_view.dart';
import '../common/markdown/prose_style.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../documents/document_status.dart';
import '../mermaid_viewer/mermaid_diagram.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import '../shell/shell_scope.dart';
import 'backlinks.dart';
import 'document_editor_view_model.dart';
import 'editing_rules.dart';
import 'embeds.dart';
import 'link_preview.dart';
import 'live_preview.dart';
import 'outline.dart';
import 'table_rules.dart';

part 'editor_blocks.dart';
part 'editor_drag_select.dart';
part 'editor_menus.dart';
part 'table_grid.dart';

/// How wide a document's text is at most: a comfortable line to read.
const documentWidth = 820.0;

/// A Markdown note you read and write in the same place: documents (Resources), project overviews (README),
/// milestones. It is shown rendered; click a block and just that block turns into its Markdown source, styled as you
/// type. Lists continue on Enter, Tab nests them, ⌘B/⌘I/⌘E/⌘K format, `/` inserts blocks and `[[` links to pages.
/// Esc selects the block: then arrows, Delete, ⌘C, ⌘X, ⌘V, ⌘D and ⌥⇧↑/↓ act on whole blocks, which can also be dragged
/// by their handle. Headings fold, tables are edited cell by cell, checkboxes tick with a click, images can be pasted
/// or dropped in. ⌘Z undoes across the whole document. Changes are saved as you type.
///
/// What it does lives in [DocumentEditorViewModel]; this draws it and passes keys on.
class DocEditor extends StatefulWidget {
  /// Creates the editor for the note at [path].
  const DocEditor({
    super.key,
    required this.repository,
    required this.nav,
    required this.path,
    this.showTitle = true,
    this.ownsUndo = false,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (links).
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  /// Whether the note's own `# Title` heading (and a `**Project:**` line under it) is shown; when not, they stay in
  /// the file, hidden.
  final bool showTitle;

  /// Whether ⌘Z on this page is the document's alone ([DocumentEditorViewModel.ownsUndo]).
  final bool ownsUndo;

  @override
  State<DocEditor> createState() => _DocEditorState();
}

class _DocEditorState extends State<DocEditor> {
  late var _vm = _makeModel();
  final _textFocus = FocusNode(debugLabel: 'doc-editor');
  final _blocksFocus = FocusNode(debugLabel: 'doc-blocks');
  final _cellFocus = FocusNode(debugLabel: 'doc-cell');
  final _scroll = ScrollController();
  final _caretKey = GlobalKey<EditableTextState>();
  final _rowKeys = <int, GlobalKey>{};
  var _outline = const <OutlineEntry>[];
  final _outlineAt = ValueNotifier<int?>(null); // the outline entry being read
  MainViewKeys? _scope;
  EditorFocus _focusWas = EditorFocus.none;
  StreamSubscription<FileDrop>? _drops;

  DocumentEditorViewModel _makeModel() => DocumentEditorViewModel(
    ownsUndo: widget.ownsUndo,
    repository: widget.repository,
    nav: widget.nav,
    path: widget.path,
    showTitle: widget.showTitle,
  )..addListener(_onModel);

  @override
  void initState() {
    super.initState();
    _drops = fileDrops.listen(_onDrop);
    _scroll.addListener(_trackOutline);
    if (_vm.focus != EditorFocus.none) _onModel(); // a new, empty note opens ready to type
  }

  @override
  void didUpdateWidget(DocEditor old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.repository != widget.repository || old.showTitle != widget.showTitle) {
      _vm.removeListener(_onModel);
      _vm.dispose();
      _vm = _makeModel();
      _focusWas = EditorFocus.none;
      _onModel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.handler.value = _onIdleKey);
  }

  @override
  void dispose() {
    if (_scope?.handler.value == _onIdleKey) _scope?.handler.value = null;
    unawaited(_drops?.cancel());
    _vm.removeListener(_onModel);
    _vm.dispose();
    _textFocus.dispose();
    _blocksFocus.dispose();
    _cellFocus.dispose();
    _scroll.dispose();
    _outlineAt.dispose();
    super.dispose();
  }

  /// The model changed: move the keyboard to where it now belongs.
  void _onModel() {
    final now = _vm.focus;
    if (now == _focusWas) return;
    _focusWas = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _vm.focus != now) return;
      switch (now) {
        case EditorFocus.text:
          _textFocus.requestFocus();
        case EditorFocus.blocks:
          _blocksFocus.requestFocus();
        case EditorFocus.cell:
          _cellFocus.requestFocus();
        case EditorFocus.none:
          // Hand the keyboard back to the shell (J/K, Esc…): the nearest enclosing Focus.
          final shell = Focus.maybeOf(context, createDependency: false);
          if (shell != null) {
            shell.requestFocus();
          } else {
            FocusManager.instance.primaryFocus?.unfocus();
          }
      }
    });
  }

  static ({bool meta, bool shift, bool alt}) get _mods {
    final hw = HardwareKeyboard.instance;
    return (meta: hw.isMetaPressed, shift: hw.isShiftPressed, alt: hw.isAltPressed);
  }

  KeyEventResult _onIdleKey(LogicalKeyboardKey key) {
    final m = _mods;
    return _vm.focus == EditorFocus.none ? _vm.onIdleKey(key, meta: m.meta, shift: m.shift) : KeyEventResult.ignored;
  }

  KeyEventResult _onTextKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final m = _mods;
    return _vm.onEditingKey(e.logicalKey, meta: m.meta, shift: m.shift, alt: m.alt);
  }

  KeyEventResult _onBlocksKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final m = _mods;
    return _vm.onBlocksKey(e.logicalKey, meta: m.meta, shift: m.shift, alt: m.alt);
  }

  KeyEventResult _onCellKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    return _vm.onCellKey(e.logicalKey, shift: _mods.shift);
  }

  /// Files dropped on the window: when over this editor, they go in before the block under the pointer.
  void _onDrop(FileDrop drop) {
    if (!mounted || !_vm.writable) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !(Offset.zero & box.size).contains(box.globalToLocal(drop.at))) return;
    final visible = _vm.visible;
    var before = visible.length;
    for (final (k, i) in visible.indexed) {
      final row = _rowKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (row == null || !row.attached) continue;
      final top = row.localToGlobal(Offset.zero).dy;
      if (drop.at.dy < top + row.size.height / 2) {
        before = k;
        break;
      }
    }
    unawaited(() async {
      for (final path in drop.paths) {
        await _vm.attachFile(path, beforeVisible: before);
        before++;
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final prose = ProseTheme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.repository, _vm]),
      builder: (context, _) {
        _vm.text.look = LivePreviewStyle(
          marker: t.textFaint,
          link: t.accent,
          dim: t.textDim,
          codeBackground: t.raised,
          mono: t.mono,
          prose: prose,
          title: _vm.active != null && _vm.isTitle(_vm.active!) ? prose.titleStyle(t) : null,
        );
        final ws = widget.repository.workspace;
        if (ws == null || !_vm.exists) {
          return Center(child: TText('${widget.path} is not in the workspace', kind: TextKind.dim));
        }
        _outline = outlineOf(
          [for (final b in _vm.doc.blocks) b.text],
          _vm.visible,
          titleBlock: _vm.isTitle(0) ? 0 : null,
        );
        WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _trackOutline() : null);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_vm.external)
              Container(
                key: const ValueKey('doc-external'),
                margin: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s3, ThemeTokens.s6, ThemeTokens.s3),
                padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s3),
                decoration: BoxDecoration(
                  color: t.warning.withValues(alpha: .12),
                  border: Border.all(color: t.warning.withValues(alpha: .45)),
                  borderRadius: BorderRadius.circular(ThemeTokens.radius),
                ),
                child: Row(
                  children: [
                    const Expanded(child: TText('This file changed on disk while you were editing it.')),
                    TButton('Load theirs', kind: ButtonKind.ghost, onPressed: _vm.loadTheirs),
                    const SizedBox(width: ThemeTokens.s2),
                    TButton('Keep mine', onPressed: _vm.keepMine),
                  ],
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => Stack(
                  children: [
                    Positioned.fill(child: _page(context, t)),
                    // The outline, where the page has a margin wide enough for it.
                    if (_outline.length >= 2 && box.maxWidth >= documentWidth + 2 * _gutter + 2 * 64)
                      Positioned(
                        top: 0,
                        bottom: 0,
                        right: ThemeTokens.s4,
                        // Centred on the page's height; clicks beside it still reach the page.
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: DocumentOutline(entries: _outline, current: _outlineAt, onPick: _jumpTo),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Where the file is, and whether it is saved: at the bottom, as on every page that shows a file.
            PathBar(
              path: widget.path,
              // Pods and projects by their names: their folders are only IDs.
              crumbs: [for (final c in pathCrumbs(widget.repository.workspace, widget.path)) (label: c, onTap: null)],
              onCopyPath: () => widget.repository.copyPath(widget.path),
              state: _vm.writable ? _vm.status : null,
              actions: [
                // The whole document, as Markdown (its title and body; what is not saved yet included).
                PathBarAction('Copy', key: const ValueKey('copy-document'), onTap: (_) => _vm.copyAll()),
                if (ShellCommands.of(context)?.showHistory case final history?)
                  PathBarAction('History', key: const ValueKey('history-button'), onTap: (_) => history(widget.path)),
                if (ShellCommands.of(context)?.share case final share?)
                  PathBarAction(
                    'Share',
                    key: const ValueKey('share-button'),
                    onTap: (anchor) => share(anchor, widget.path),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  /// The page: the document's column, centred, in its scroll view.
  Widget _page(BuildContext context, ThemeTokens t) => Focus(
    focusNode: _blocksFocus,
    onKeyEvent: _onBlocksKey,
    child: ListView(
      key: const ValueKey('doc'),
      controller: _scroll,
      padding: const EdgeInsets.only(top: ThemeTokens.s3, bottom: ThemeTokens.s6 * 2),
      children: [
        // A centred reading column: the gutter on the left, as much room on the right, so the text
        // itself is centred in the page.
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: documentWidth + 2 * _gutter),
            // Each block has a gutter on both sides (drag at the left, copy at the right); the rest of the page
            // keeps the right one as padding. Dragging across blocks selects them.
            child: _DragSelect(vm: _vm, rowKeys: _rowKeys, scroll: _scroll, child: _body(context, t)),
          ),
        ),
      ],
    ),
  );

  /// Which outline entry is being read, from where the headings are on screen.
  void _trackOutline() {
    final view = _scroll.hasClients ? _scroll.position.context.notificationContext?.findRenderObject() : null;
    if (view is! RenderBox || !view.attached || _outline.isEmpty) return;
    final top = view.localToGlobal(Offset.zero).dy;
    final tops = <double>[];
    for (final e in _outline) {
      final row = _rowKeys[e.block]?.currentContext?.findRenderObject();
      if (row is! RenderBox || !row.attached) return;
      tops.add(row.localToGlobal(Offset.zero).dy - top);
    }
    final at = _scroll.position;
    _outlineAt.value = currentOutlineEntry(
      tops,
      atEnd: at.maxScrollExtent > 0 && at.pixels >= at.maxScrollExtent - 1,
      viewHeight: view.size.height,
    );
  }

  /// Scrolls heading [e] to the top.
  void _jumpTo(OutlineEntry e) {
    final row = _rowKeys[e.block]?.currentContext;
    if (row == null) return;
    unawaited(Scrollable.ensureVisible(row, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic));
  }

  Widget _body(BuildContext context, ThemeTokens t) {
    final visible = _vm.visible;
    final writable = _vm.writable;
    final linked = backlinksTo(widget.repository.workspace!, widget.path).isNotEmpty;
    _rowKeys.removeWhere((i, _) => i >= _vm.doc.blocks.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A pod document's status, above its title (F-34).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _gutter),
          child: DocumentFacts(
            repository: widget.repository,
            nav: widget.nav,
            path: widget.path,
            setStatus: _vm.setStatus,
            newVersion: _vm.newVersion,
          ),
        ),
        for (final (k, i) in visible.indexed)
          _BlockRow(
            key: _rowKeys.putIfAbsent(i, GlobalKey.new),
            vm: _vm,
            index: i,
            position: k,
            child: i == _vm.active ? _activeBlock(t) : _renderedBlock(i, t),
          ),
        if (visible.isEmpty && !writable)
          Padding(
            padding: const EdgeInsets.only(top: ThemeTokens.s4, left: _gutter, right: _gutter),
            child: Text('Nothing written yet.', style: t.dim),
          ),
        if (writable)
          _DropTail(
            vm: _vm,
            position: visible.length,
            child: GestureDetector(
              key: const ValueKey('doc-tail'),
              behavior: HitTestBehavior.opaque,
              onTap: _vm.openTail,
              child: SizedBox(
                // Room to click below the last block; less when "Linked from" follows.
                height: visible.isEmpty ? 160 : (linked ? 72 : 240),
                child: visible.isEmpty && _vm.active == null
                    ? Padding(
                        padding: const EdgeInsets.only(top: ThemeTokens.s4, left: _gutter),
                        child: Text('Nothing written yet. Click to start writing, or type / for blocks.', style: t.dim),
                      )
                    : null,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _gutter),
          child: Backlinks(repository: widget.repository, nav: widget.nav, path: widget.path),
        ),
      ],
    );
  }

  /// The block being edited: its Markdown, styled as it is typed, with the `/` or `[[` menu hanging from the caret.
  Widget _activeBlock(ThemeTokens t) {
    return Padding(
      key: const ValueKey('block-editor'),
      padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
      child: _CaretMenu(
        vm: _vm,
        caretKey: _caretKey,
        child: DecoratedBox(
          decoration: BoxDecoration(color: t.hover, borderRadius: BorderRadius.circular(ThemeTokens.radius - 2)),
          child: Focus(
            onKeyEvent: _onTextKey,
            child: TEditable(
              editableKey: _caretKey,
              controller: _vm.text,
              focusNode: _textFocus,
              style: ProseTheme.of(context).bodyStyle(t),
              maxLines: null,
            ),
          ),
        ),
        // A diagram being written is drawn below its code as you type.
        below: ListenableBuilder(
          listenable: _vm.text,
          builder: (context, _) {
            final source = mermaidSource(_vm.text.text);
            return source == null || source.trim().isEmpty
                ? const SizedBox.shrink()
                : Padding(
                    key: const ValueKey('mermaid-preview'),
                    padding: const EdgeInsets.only(top: ThemeTokens.s3),
                    child: MermaidDiagram(source, debounce: const Duration(milliseconds: 300)),
                  );
          },
        ),
      ),
    );
  }

  Widget _renderedBlock(int i, ThemeTokens t) {
    final ws = widget.repository.workspace!;
    final text = _vm.doc.blocks[i].text;
    final writable = _vm.writable;
    if (isTable(text)) {
      return _TableGrid(vm: _vm, index: i, cellFocus: _cellFocus, onCellKey: _onCellKey);
    }
    return MouseRegion(
      key: ValueKey('block-$i'),
      cursor: writable ? SystemMouseCursors.text : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: writable
            ? () => HardwareKeyboard.instance.isShiftPressed && _vm.selected != null
                  ? _vm.selectBlock(i, extend: true)
                  : _vm.activate(i)
            : null,
        child: text.trim().isEmpty
            ? const SizedBox(height: ThemeTokens.s4)
            : MarkdownView(
                text,
                embed: noteEmbeds(widget.repository, widget.nav, fromPath: widget.path),
                linkable: (target) => _vm.resolve(target) != null,
                onLink: _vm.followLink,
                preview: (target) {
                  final to = _vm.resolve(target);
                  return to == null ? null : linkPreview(ws, to);
                },
                onCreate: writable ? (target) => unawaited(_vm.createLinkedDocument(target)) : null,
                onToggleTask: writable ? (n) => _vm.toggleTaskAt(i, n) : null,
                codeBlock: diagramBlocks,
                title: _vm.isTitle(i),
              ),
      ),
    );
  }
}
