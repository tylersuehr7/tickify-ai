// The Library's rows: a folder or document, and the field a new one (or a rename) is typed in.
part of 'library_page.dart';

/// A folder (click: open or close; + makes something in it) or a document (click: write in it). ⋯ or a right click
/// renames it or moves it to the trash.
class _EntryTile extends StatefulWidget {
  const _EntryTile({super.key, required this.vm, required this.row});
  final LibraryViewModel vm;
  final EntryRow row;

  @override
  State<_EntryTile> createState() => _EntryTileState();
}

class _EntryTileState extends State<_EntryTile> {
  var _hover = false;
  final _menu = OverlayPortalController();
  var _anchor = Rect.zero;
  var _entries = const <MenuEntry>[];
  FocusNode? _returnFocus; // the menu takes the keyboard; it goes back here when the menu closes

  LibraryEntry get _entry => widget.row.entry;

  void _show(Rect anchor, List<MenuEntry> entries) {
    _returnFocus = FocusManager.instance.primaryFocus;
    setState(() {
      _anchor = anchor;
      _entries = entries;
    });
    _menu.show();
  }

  void _hide() {
    if (!_menu.isShowing) return;
    _menu.hide();
    final back = _returnFocus;
    _returnFocus = null;
    if (back != null && back.context != null) back.requestFocus();
    if (mounted) setState(() {});
  }

  /// [then], after the menu closes.
  VoidCallback _close(VoidCallback then) => () {
    _hide();
    then();
  };

  List<MenuEntry> get _newEntries => [
    MenuItem('library-new-document-in', 'New document', _close(() => widget.vm.startNew(_entry.path, folder: false))),
    MenuItem('library-new-folder-in', 'New folder', _close(() => widget.vm.startNew(_entry.path, folder: true))),
  ];

  List<MenuEntry> get _moreEntries => [
    MenuItem('library-rename', 'Rename', _close(() => widget.vm.startRename(_entry.path))),
    const MenuDivider(),
    MenuItem('library-delete', 'Move to trash', _close(() => widget.vm.delete(_entry.path)), detail: '⌘Z undoes'),
  ];

  Rect _rectOf(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final vm = widget.vm, e = _entry, row = widget.row;
    if (vm.renaming == e.path) {
      return _NameField(
        key: ValueKey('library-rename-${e.path}'),
        depth: row.depth,
        folder: e.folder,
        initial: e.name,
        placeholder: e.folder ? 'Folder name' : 'Document title',
        error: vm.error,
        onSubmit: vm.commit,
        onCancel: vm.cancel,
      );
    }
    final writable = vm.writable;
    final actions = _hover || _menu.isShowing;
    return OverlayPortal(
      controller: _menu,
      overlayChildBuilder: (_) =>
          PopoverMenu(id: 'library-menu', anchor: _anchor, width: 210, entries: _entries, onClose: _hide),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => e.folder ? vm.toggle(e.path) : vm.open(e.path),
          onSecondaryTapUp: writable
              ? (d) => _show(Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1), _moreEntries)
              : null,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
            decoration: BoxDecoration(
              color: actions ? t.hover : const Color(0x00000000),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              children: [
                SizedBox(width: _indentFor(row.depth)),
                if (e.folder) _Chevron(open: row.open, color: t.textFaint) else const SizedBox(width: 16),
                const SizedBox(width: ThemeTokens.s2),
                if (e.folder) FolderGlyph(color: t.textDim, open: row.open) else DocGlyph(color: t.textFaint),
                const SizedBox(width: ThemeTokens.s3),
                // The name takes the free space, so the dates line up under their heading on every row.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: TText(e.name)),
                      if (e.folder) ...[
                        const SizedBox(width: ThemeTokens.s3),
                        Text('${documentCount(e)}', style: t.small.copyWith(color: t.textFaint)),
                      ],
                    ],
                  ),
                ),
                if (writable)
                  AnimatedOpacity(
                    duration: ThemeTokens.quick,
                    opacity: actions ? 1 : 0,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e.folder)
                          Builder(
                            builder: (context) => _RowButton(
                              key: ValueKey('library-add-${e.path}'),
                              glyph: '+',
                              tooltip: 'New document or folder in ${e.name}',
                              onTap: () => _show(_rectOf(context), _newEntries),
                            ),
                          ),
                        Builder(
                          builder: (context) => _RowButton(
                            key: ValueKey('library-more-${e.path}'),
                            glyph: '⋯',
                            tooltip: 'Rename or move to trash',
                            onTap: () => _show(_rectOf(context), _moreEntries),
                          ),
                        ),
                      ],
                    ),
                  ),
                SizedBox(
                  width: _dateWidth,
                  child: e.folder
                      ? null
                      : Text(
                          relativeDate(_updated(vm.repository, e.path), DateTime.now()) ?? '',
                          textAlign: TextAlign.right,
                          style: t.small.copyWith(color: t.textFaint),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// When the document at [path] last changed: its `updated` date, else the file's.
DateTime? _updated(WorkspaceRepository repository, String path) {
  final n = repository.workspace?.notes[path];
  final dated = parseDate(n?.string('updated'));
  if (dated != null) return dated;
  final root = repository.root;
  if (root == null) return null;
  try {
    return File('$root/$path').statSync().modified;
  } on Object {
    return null;
  }
}

/// A small square button on a row.
class _RowButton extends StatefulWidget {
  const _RowButton({super.key, required this.glyph, required this.tooltip, required this.onTap});
  final String glyph, tooltip;
  final VoidCallback onTap;

  @override
  State<_RowButton> createState() => _RowButtonState();
}

class _RowButtonState extends State<_RowButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          label: widget.tooltip,
          button: true,
          child: Container(
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(left: ThemeTokens.s1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? t.hover : null,
              borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
            ),
            child: Text(widget.glyph, style: t.body.copyWith(color: _hover ? t.text : t.textDim, fontSize: 14)),
          ),
        ),
      ),
    );
  }
}

/// The field a new document or folder, or a new name, is typed in: Enter makes it, Esc (or clicking away) leaves it.
class _NameField extends StatefulWidget {
  const _NameField({
    super.key,
    required this.depth,
    required this.folder,
    required this.initial,
    required this.placeholder,
    required this.error,
    required this.onSubmit,
    required this.onCancel,
  });
  final int depth;
  final bool folder;
  final String initial, placeholder;
  final String? error;
  final Future<bool> Function(String name) onSubmit;
  final VoidCallback onCancel;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  final _focus = FocusNode(debugLabel: 'library-name');
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && !_busy && mounted) widget.onCancel(); // clicked away
    });
    // The shell holds focus; take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String name) async {
    _busy = true;
    final ok = await widget.onSubmit(name);
    if (!mounted) return;
    _busy = false;
    if (!ok) _focus.requestFocus(); // refused: try another name
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: _indentFor(widget.depth) + 16 + ThemeTokens.s2),
              if (widget.folder) FolderGlyph(color: t.textDim) else DocGlyph(color: t.textFaint),
              const SizedBox(width: ThemeTokens.s3),
              SizedBox(
                width: 320,
                child: Focus(
                  onKeyEvent: (node, e) {
                    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                      widget.onCancel();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TInput(
                    controller: _text,
                    focusNode: _focus,
                    placeholder: widget.placeholder,
                    error: widget.error != null,
                    onSubmitted: _submit,
                  ),
                ),
              ),
            ],
          ),
          if (widget.error case final error?)
            Padding(
              padding: EdgeInsets.only(
                left: _indentFor(widget.depth) + 16 + ThemeTokens.s2 + 16 + ThemeTokens.s3,
                top: 4,
              ),
              child: Text(
                error,
                key: const ValueKey('library-error'),
                style: t.small.copyWith(color: t.danger),
              ),
            ),
        ],
      ),
    );
  }
}
