// The Documents list's rows: a document's name, status and dates, with its menu; and the column headings.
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
    required this.versions,
  });
  final DocEntry doc;
  final String? root;
  final DateTime now;
  final bool selected, writable;
  final bool versions; // whether the list has a Version column (a team's documents)
  final VoidCallback onOpen, onRename, onDelete;
  final VoidCallback? onStatus; // picks its status (a team's document, in a writable workspace)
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
                // Its status, before its name, as on an issue's row.
                if (d.status case final status?)
                  _StatusMark(key: ValueKey('status-${d.note.path}'), status: status, onTap: widget.onStatus),
                // The name takes the free space, so the dates line up under their headings on every row.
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
                if (widget.versions)
                  _Cell(key: ValueKey('version-${d.note.path}'), text: d.version, width: _versionWidth),
                _Cell(key: ValueKey('created-${d.note.path}'), text: shortDate(d.created, widget.now)),
                _Cell(key: ValueKey('updated-${d.note.path}'), text: relativeDate(d.updated, widget.now)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _dateWidth = 120.0, _versionWidth = 80.0;

/// The room a status takes before a name: its icon and the gap after it.
const _statusRoom = 14.0 + ThemeTokens.s3;

/// The column headings over the documents.
class _Heads extends StatelessWidget {
  const _Heads({required this.status});
  final bool status; // whether the rows show a status before the name

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        ThemeTokens.s4 + 16 + ThemeTokens.s4 + (status ? _statusRoom : 0), // over the names
        ThemeTokens.s1,
        ThemeTokens.s4,
        ThemeTokens.s2,
      ),
      child: Row(
        children: [
          Expanded(child: Text('Document', style: style)),
          if (status)
            SizedBox(
              width: _versionWidth,
              child: Text('Version', textAlign: TextAlign.right, style: style),
            ),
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

/// A value in a column at the right (a version, a date), right-aligned.
class _Cell extends StatelessWidget {
  const _Cell({super.key, required this.text, this.width = _dateWidth});
  final String? text;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox(
      width: width,
      child: Text(
        text ?? '—',
        textAlign: TextAlign.right,
        style: t.small.copyWith(color: t.textDim, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// A document's status icon, before its name: click to change it.
class _StatusMark extends StatelessWidget {
  const _StatusMark({super.key, required this.status, required this.onTap});
  final String status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        label: 'Status: $status',
        button: onTap != null,
        child: Padding(
          padding: const EdgeInsets.only(right: ThemeTokens.s3),
          child: StatusIcon(documentGlyphFor(status)),
        ),
      ),
    ),
  );
}
