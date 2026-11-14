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

class _EntryTileState extends State<_EntryTile> with RowMenuHost {
  var _hover = false;
  Timer? _openTimer; // a drag held over this closed folder opens it

  LibraryEntry get _entry => widget.row.entry;

  /// Where something new goes from this row: into a folder, beside a document.
  String get _here => _entry.folder ? _entry.path : parentFolder(_entry.path);

  List<MenuEntry> get _newEntries => [
    MenuItem(
      'library-new-document-in',
      'New document',
      closingRowMenu(() => widget.vm.startNew(_here, folder: false)),
      leading: const MenuGlyph(MenuGlyphKind.newDocument),
    ),
    MenuItem(
      'library-new-folder-in',
      'New folder',
      closingRowMenu(() => widget.vm.startNew(_here, folder: true)),
      leading: const MenuGlyph(MenuGlyphKind.newFolder),
    ),
  ];

  /// The row's menu (right click, Control-click, or ⋯): make something here, rename it, or trash it.
  List<MenuEntry> get _menuEntries => [
    ..._newEntries,
    const MenuDivider(),
    MenuItem(
      'library-rename',
      'Rename',
      closingRowMenu(() => widget.vm.startRename(_entry.path)),
      leading: const MenuGlyph(MenuGlyphKind.rename),
    ),
    const MenuDivider(),
    MenuItem(
      'library-delete',
      'Move to trash',
      closingRowMenu(() => widget.vm.delete(_entry.path)),
      detail: '⌘Z undoes',
      leading: const MenuGlyph(MenuGlyphKind.trash),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final vm = widget.vm, e = _entry, row = widget.row;
    if (vm.renaming == e.path) {
      return NameField(
        key: ValueKey('library-rename-${e.path}'),
        indent: _indentFor(row.depth) + 16 + ThemeTokens.s2,
        leading: e.folder ? FolderGlyph(color: t.textDim) : DocGlyph(color: t.textFaint),
        errorKey: 'library-error',
        initial: e.name,
        placeholder: e.folder ? 'Folder name' : 'Document title',
        error: vm.error,
        onSubmit: vm.commit,
        onCancel: vm.cancel,
      );
    }
    final writable = vm.writable;
    final actions = _hover || rowMenuShowing;
    // A folder takes what is dropped on it; a document, beside it.
    final dropInto = e.folder ? e.path : parentFolder(e.path);
    Widget tile({required bool target}) => MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          // Control-click is the Mac's other right click.
          if (writable && HardwareKeyboard.instance.isControlPressed) {
            return showRowMenu(rowMenuAt(d.globalPosition), _menuEntries);
          }
          e.folder ? vm.toggle(e.path) : vm.open(e.path);
        },
        onSecondaryTapUp: writable ? (d) => showRowMenu(rowMenuAt(d.globalPosition), _menuEntries) : null,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
          decoration: BoxDecoration(
            color: target ? t.accent.withValues(alpha: .12) : (actions ? t.hover : const Color(0x00000000)),
            border: Border.all(color: target ? t.accent.withValues(alpha: .55) : const Color(0x00000000)),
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
                          builder: (context) => RowButton(
                            key: ValueKey('library-add-${e.path}'),
                            glyph: '+',
                            tooltip: 'New document or folder in ${e.name}',
                            onTap: () => showRowMenu(rowMenuUnder(context), _newEntries),
                          ),
                        ),
                      Builder(
                        builder: (context) => RowButton(
                          key: ValueKey('library-more-${e.path}'),
                          glyph: '⋯',
                          tooltip: 'More: new, rename, move to trash',
                          onTap: () => showRowMenu(rowMenuUnder(context), _menuEntries),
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
                        relativeDate(_updated(vm.repository, e.path), vm.repository.clock.now()) ?? '',
                        textAlign: TextAlign.right,
                        style: t.small.copyWith(color: t.textFaint),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    return withRowMenu(
      id: 'library-menu',
      child: DragTarget<String>(
        onWillAcceptWithDetails: (d) => writable && canMoveInto(d.data, dropInto),
        onAcceptWithDetails: (d) {
          _openTimer?.cancel();
          unawaited(vm.move(d.data, dropInto));
        },
        // Held over a closed folder for a moment, it opens (to drop deeper).
        onMove: (_) {
          if (e.folder && !row.open && _openTimer == null) {
            _openTimer = Timer(const Duration(milliseconds: 700), () {
              _openTimer = null;
              if (mounted && !widget.row.open) vm.toggle(e.path);
            });
          }
        },
        onLeave: (_) {
          _openTimer?.cancel();
          _openTimer = null;
        },
        builder: (context, candidates, _) {
          final shown = tile(target: candidates.isNotEmpty);
          if (!writable) return shown;
          return Draggable<String>(
            key: ValueKey('library-drag-${e.path}'),
            data: e.path,
            feedback: _DragChip(name: e.name, folder: e.folder),
            childWhenDragging: Opacity(opacity: .4, child: shown),
            child: shown,
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _openTimer?.cancel();
    super.dispose();
  }
}

/// What follows the pointer while a document or folder is dragged.
class _DragChip extends StatelessWidget {
  const _DragChip({required this.name, required this.folder});
  final String name;
  final bool folder;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radius),
        boxShadow: ThemeTokens.popoverShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (folder) FolderGlyph(color: t.textDim) else DocGlyph(color: t.textFaint),
          const SizedBox(width: ThemeTokens.s2),
          Text(name, style: t.body),
        ],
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
