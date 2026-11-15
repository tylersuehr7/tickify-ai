// The Documents list's rows: a document's name, then its status, version and dates (the shared columns), with its menu.
part of 'documents_view.dart';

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
    required this.onStatus,
    required this.onNewVersion,
  });
  final DocEntry doc;
  final String? root;
  final DateTime now;
  final bool selected, writable;
  final VoidCallback onOpen, onRename, onDelete;
  final VoidCallback? onStatus; // picks its status (in a writable workspace)
  final VoidCallback? onNewVersion; // makes a new version (a final one that is the latest)

  @override
  State<_DocRow> createState() => _DocRowState();
}

class _DocRowState extends State<_DocRow> with RowMenuHost {
  var _hover = false;

  /// The row's menu: set its status, rename, show in its folder, copy a link, move to the trash. A read-only
  /// workspace's only shows and copies.
  List<MenuEntry> get _menuEntries {
    final d = widget.doc, root = widget.root;
    return [
      if (widget.writable) ...[
        if (widget.onStatus case final onStatus? when d.status != null)
          MenuItem(
            'document-set-status',
            'Set status…',
            closingRowMenu(onStatus),
            detail: d.status,
            leading: StatusIcon(documentGlyphFor(d.status!)),
          ),
        MenuItem(
          'document-rename',
          'Rename',
          closingRowMenu(widget.onRename),
          leading: const MenuGlyph(MenuGlyphKind.rename),
        ),
        if (widget.onNewVersion case final onNewVersion?)
          MenuItem(
            'document-new-version',
            'New version…',
            closingRowMenu(onNewVersion),
            detail: d.version,
            leading: const MenuGlyph(MenuGlyphKind.newDocument),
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
            height: 36, // as a Library's rows
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
            decoration: BoxDecoration(
              color: widget.selected ? t.selected : (actions ? t.hover : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              children: [
                DocGlyph(color: widget.selected ? t.accent : t.textFaint),
                const SizedBox(width: ThemeTokens.s4),
                // The name takes the free space, so the columns line up under their headings on every row.
                Expanded(
                  child: Row(
                    children: [
                      // A superseded version is struck through (F-40).
                      Flexible(
                        child: d.supersededBy == null
                            ? TText(d.name)
                            : Text(
                                d.name,
                                key: ValueKey('superseded-${d.note.path}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.body.copyWith(
                                  color: t.textFaint,
                                  decoration: TextDecoration.lineThrough,
                                  decorationColor: t.textFaint,
                                ),
                              ),
                      ),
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
                      tooltip: 'More: status, rename, show in its folder, copy link, move to trash',
                      onTap: () => showRowMenu(rowMenuUnder(context), _menuEntries),
                    ),
                  ),
                ),
                DocumentColumns(path: d.note.path, doc: d, now: widget.now, onStatus: widget.onStatus),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a row's name starts, past its padding and glyph.
const _nameStart = ThemeTokens.s4 + 16 + ThemeTokens.s4;
