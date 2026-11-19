// The combined Library's sections: each library's heading (its owner's mark and name), and the one line of a
// section with nothing in it.
part of 'library_page.dart';

/// A section's heading: whose library it is (the workspace's mark, a pod's in its color, a project's status with its
/// ID), with how many documents it holds. A click (or ← and →) folds and unfolds it; + or a right click makes
/// something in it; a document or folder dropped on it moves to the top of that library.
class _SectionTile extends StatefulWidget {
  const _SectionTile({super.key, required this.vm, required this.row, required this.first});
  final LibraryViewModel vm;
  final SectionRow row;
  final bool first; // the list's first row: no space above it

  @override
  State<_SectionTile> createState() => _SectionTileState();
}

class _SectionTileState extends State<_SectionTile> with RowMenuHost {
  var _hover = false;

  LibrarySection get _section => widget.row.section;

  List<MenuEntry> get _menuEntries =>
      _newEntriesIn(context, widget.vm, _section.root, (then) => closingRowMenu(then)());

  Widget _mark(ThemeTokens t) {
    final s = _section;
    return SizedBox.square(
      dimension: 16,
      child: Center(
        child: switch (s.owner) {
          LibraryOwner.workspace => WorkspaceMark(
            widget.vm.repository.workspace?.info.title ?? p.basename(widget.vm.repository.root ?? ''),
            size: 16,
          ),
          LibraryOwner.pod => PodMark(name: s.title, podKey: s.pod ?? '', size: 16),
          LibraryOwner.project => StatusIcon(statusGlyphFor(s.projectStatus ?? '')),
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final vm = widget.vm, row = widget.row, s = _section;
    final writable = vm.writable;
    final actions = _hover || rowMenuShowing;
    final nested = s.owner == LibraryOwner.project;
    Widget tile({required bool target}) => MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          if (writable && HardwareKeyboard.instance.isControlPressed) {
            return showRowMenu(rowMenuAt(d.globalPosition), _menuEntries);
          }
          vm.toggle(s.root);
        },
        onSecondaryTapUp: writable ? (d) => showRowMenu(rowMenuAt(d.globalPosition), _menuEntries) : null,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: _rowHeight,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
          decoration: BoxDecoration(
            color: target
                ? t.accent.withValues(alpha: .12)
                : vm.cursor == s.root
                ? t.selected
                : (actions ? t.hover : const Color(0x00000000)),
            border: Border.all(color: target ? t.accent.withValues(alpha: .55) : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              SizedBox(width: _indentFor(row.depth)),
              _Chevron(open: row.open, color: t.textFaint),
              const SizedBox(width: ThemeTokens.s2),
              _mark(t),
              const SizedBox(width: ThemeTokens.s3),
              // The name takes the free space, so + sits where a row's ⋯ does, before the columns.
              Expanded(
                child: Row(
                  children: [
                    if (s.project case final id?) ...[
                      TText(id, kind: TextKind.mono),
                      const SizedBox(width: ThemeTokens.s3),
                    ],
                    Flexible(
                      child: Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: nested ? t.body : t.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: ThemeTokens.s3),
                    Text('${row.documents}', style: t.small.copyWith(color: t.textFaint)),
                  ],
                ),
              ),
              if (writable)
                AnimatedOpacity(
                  duration: ThemeTokens.quick,
                  opacity: actions ? 1 : 0,
                  child: Builder(
                    builder: (context) => RowButton(
                      key: ValueKey('library-section-add-${s.root}'),
                      glyph: '+',
                      tooltip: 'New document or folder in ${s.title}',
                      onTap: () => showRowMenu(rowMenuUnder(context), _menuEntries),
                    ),
                  ),
                ),
              const SizedBox(width: documentStatusWidth + documentVersionWidth + 2 * documentDateWidth),
            ],
          ),
        ),
      ),
    );
    final gap = _extentOf(row, first: widget.first) - _rowHeight;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Between one owner's libraries and the next's: a hairline, with air either side.
        if (gap > 0)
          SizedBox(
            height: gap,
            child: const Center(child: TDivider()),
          ),
        withRowMenu(
          id: 'library-menu',
          child: DragTarget<String>(
            onWillAcceptWithDetails: (d) => writable && canMoveInto(d.data, s.root),
            onAcceptWithDetails: (d) => unawaited(vm.move(d.data, s.root)),
            builder: (context, candidates, _) => tile(target: candidates.isNotEmpty),
          ),
        ),
      ],
    );
  }
}

/// A section with nothing in it, in one quiet line: the workspace's (a pod's or a project's with nothing has no
/// section). A document or folder dropped on it goes to that library.
class _EmptyTile extends StatelessWidget {
  const _EmptyTile({super.key, required this.vm, required this.row});
  final LibraryViewModel vm;
  final EmptyRow row;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final root = row.section.root;
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => vm.writable && canMoveInto(d.data, root),
      onAcceptWithDetails: (d) => unawaited(vm.move(d.data, root)),
      builder: (context, candidates, _) {
        final target = candidates.isNotEmpty;
        return AnimatedContainer(
          duration: ThemeTokens.quick,
          height: _rowHeight,
          // Where a document's name would be.
          padding: EdgeInsets.only(left: _indentFor(row.depth) + _nameStart, right: ThemeTokens.s4),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: target ? t.accent.withValues(alpha: .12) : const Color(0x00000000),
            border: Border.all(color: target ? t.accent.withValues(alpha: .55) : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Text(
            target ? 'Drop to move here' : 'Nothing here yet',
            style: t.small.copyWith(color: target ? t.accent : t.textFaint),
          ),
        );
      },
    );
  }
}
