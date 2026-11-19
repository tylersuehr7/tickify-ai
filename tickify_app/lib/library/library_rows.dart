// The Library's rows: a folder or document, and the field a new one (or a rename) is typed in.
part of 'library_page.dart';

/// A folder (click: open or close; + makes something in it) or a document (click: write in it), with a document's
/// status (a button that changes it), version and dates in their columns. ⋯ or a right click sets the status, makes a
/// new version, renames, shows it in its folder, copies a link, or moves it to the trash.
class _EntryTile extends StatefulWidget {
  const _EntryTile({super.key, required this.vm, required this.row, this.doc});
  final LibraryViewModel vm;
  final EntryRow row;
  final DocEntry? doc; // a document's status, version and dates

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
    if (ShellCommands.of(context) case final commands? when widget.vm.hasTemplates)
      MenuItem(
        'library-new-from-template-in',
        'New from template…',
        closingRowMenu(() => commands.newDocument(folder: _here)),
        leading: const MenuGlyph(MenuGlyphKind.newDocument),
      ),
    MenuItem(
      'library-new-folder-in',
      'New folder',
      closingRowMenu(() => widget.vm.startNew(_here, folder: true)),
      leading: const MenuGlyph(MenuGlyphKind.newFolder),
    ),
  ];

  /// Whether a right click opens a menu: always in a writable workspace; in a read-only one, a document's.
  bool get _hasMenu => widget.vm.writable || widget.doc != null;

  /// What a document's menu offers whether or not the workspace can be written: show it in its folder, copy a link.
  List<MenuEntry> _readEntries(DocEntry d, String? root) => [
    if (root != null)
      MenuItem(
        'library-reveal',
        'Show in its folder',
        closingRowMenu(() => showInFolder(p.join(root, d.note.path))),
        leading: const MenuGlyph(MenuGlyphKind.reveal),
      ),
    MenuItem(
      'library-copy-link',
      'Copy link',
      closingRowMenu(() => copyText('[[${d.name}]]')),
      detail: '[[${d.name}]]',
      leading: const MenuGlyph(MenuGlyphKind.link),
    ),
  ];

  /// Picks the document's status; null when it can't change (a folder, a superseded version, read-only).
  VoidCallback? get _pickStatus {
    final d = widget.doc, commands = ShellCommands.of(context);
    if (d == null || d.status == null || d.supersededBy != null || !widget.vm.writable || commands == null) return null;
    return () => commands.pick(documentStatusSpec(widget.vm.repository, d.note.path));
  }

  /// Picks a minor or major new version; null unless the document is final and the latest (F-35).
  VoidCallback? get _pickVersion {
    final d = widget.doc, ws = widget.vm.repository.workspace, commands = ShellCommands.of(context);
    if (d == null || ws == null || !widget.vm.writable || commands == null || !canSupersede(ws, d.note.path)) {
      return null;
    }
    final repository = widget.vm.repository;
    return () => commands.pick(
      documentVersionSpec(
        repository,
        d.note.path,
        apply: ({required major}) => repository.apply(NewDocumentVersion(d.note.path, major: major)),
      ),
    );
  }

  /// The row's menu (right click, Control-click, or ⋯): make something here; a document's status and new version;
  /// rename; show it, copy a link to it; trash it.
  List<MenuEntry> get _menuEntries {
    final d = widget.doc, root = widget.vm.repository.root;
    final status = _pickStatus, version = _pickVersion;
    // A read-only workspace's document: only what reads it (show it, copy a link to it).
    if (!widget.vm.writable) return d == null ? const [] : _readEntries(d, root);
    return [
      ..._newEntries,
      const MenuDivider(),
      if (status != null)
        MenuItem(
          'library-set-status',
          'Set status…',
          closingRowMenu(status),
          detail: d!.status,
          leading: StatusIcon(documentGlyphFor(d.status!)),
        ),
      if (version != null)
        MenuItem(
          'library-new-version',
          'New version…',
          closingRowMenu(version),
          detail: d!.version,
          leading: const MenuGlyph(MenuGlyphKind.newDocument),
        ),
      MenuItem(
        'library-rename',
        'Rename',
        closingRowMenu(() => widget.vm.startRename(_entry.path)),
        leading: const MenuGlyph(MenuGlyphKind.rename),
      ),
      if (d != null) ...[const MenuDivider(), ..._readEntries(d, root)],
      const MenuDivider(),
      MenuItem(
        'library-delete',
        'Move to trash',
        closingRowMenu(() => widget.vm.delete(_entry.path)),
        detail: '⌘Z undoes',
        leading: const MenuGlyph(MenuGlyphKind.trash),
      ),
    ];
  }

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
    final d = widget.doc;
    final now = vm.repository.clock.now();
    final superseded = d?.supersededBy != null;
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
          if (_hasMenu && HardwareKeyboard.instance.isControlPressed) {
            return showRowMenu(rowMenuAt(d.globalPosition), _menuEntries);
          }
          e.folder ? vm.toggle(e.path) : vm.open(e.path);
        },
        onSecondaryTapUp: _hasMenu ? (d) => showRowMenu(rowMenuAt(d.globalPosition), _menuEntries) : null,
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
              // The name takes the free space, so the columns line up under their headings on every row.
              Expanded(
                child: Row(
                  children: [
                    // A superseded version is struck through (F-35).
                    Flexible(
                      child: superseded
                          ? Text(
                              e.name,
                              key: ValueKey('superseded-${e.path}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.body.copyWith(
                                color: t.textFaint,
                                decoration: TextDecoration.lineThrough,
                                decorationColor: t.textFaint,
                              ),
                            )
                          : TText(e.name),
                    ),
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
                      Builder(
                        builder: (context) => RowButton(
                          key: ValueKey('library-more-${e.path}'),
                          glyph: '⋯',
                          tooltip: 'More: new, status, version, rename, copy link, move to trash',
                          onTap: () => showRowMenu(rowMenuUnder(context), _menuEntries),
                        ),
                      ),
                    ],
                  ),
                ),
              DocumentColumns(path: e.path, doc: d, now: now, onStatus: _pickStatus, keyPrefix: 'library-'),
            ],
          ),
        ),
      ),
    );
    return withRowMenu(
      id: 'library-menu',
      width: 240,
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
