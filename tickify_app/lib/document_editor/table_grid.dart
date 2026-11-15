// A Markdown table drawn as a grid whose cells are edited in place.
part of 'document_editor.dart';

/// Table block [index] as a grid: click a cell to edit it (Tab, Shift+Tab and Enter move on; Esc stops), and add rows
/// and columns with the buttons below. Right click (or Control-click) a cell for its row's and column's menu: add a
/// row above or below, a column left or right, or remove either. Its Markdown source is still there: select the block
/// and press Enter.
class _TableGrid extends StatefulWidget {
  const _TableGrid({required this.vm, required this.index, required this.cellFocus, required this.onCellKey});
  final DocumentEditorViewModel vm;
  final int index;
  final FocusNode cellFocus;
  final FocusOnKeyEventCallback onCellKey;

  @override
  State<_TableGrid> createState() => _TableGridState();
}

/// Room for a menu glyph, so items without one line up with those that have one.
const _noGlyph = SizedBox.square(dimension: 16);

class _TableGridState extends State<_TableGrid> with RowMenuHost {
  var _hover = false;
  ({int row, int col})? _target; // the cell whose menu is open

  /// The menu for the cell at [row], [col] of a table [rows] by [width]: its row, then its column. The header row has
  /// no row above it and is never removed; a table's only column stays.
  void _showMenu(Offset at, int row, int col, int rows, int width) {
    final vm = widget.vm, i = widget.index;
    VoidCallback act(void Function() f) => closingRowMenu(() {
      setState(() => _target = null);
      f();
    });
    setState(() => _target = (row: row, col: col));
    showRowMenu(rowMenuAt(at), [
      const MenuLabel('Row'),
      if (row > 0)
        MenuItem(
          'table-row-above',
          'Add row above',
          act(() => vm.insertTableRow(i, row, above: true)),
          leading: _noGlyph,
        ),
      MenuItem(
        'table-row-below',
        'Add row below',
        act(() => vm.insertTableRow(i, row, above: false)),
        leading: _noGlyph,
      ),
      if (row > 0)
        MenuItem(
          'table-row-remove',
          'Remove row',
          act(() => vm.removeTableRow(i, row)),
          leading: const MenuGlyph(MenuGlyphKind.trash),
        ),
      const MenuDivider(),
      const MenuLabel('Column'),
      MenuItem(
        'table-column-left',
        'Add column left',
        act(() => vm.insertTableColumn(i, col, left: true)),
        leading: _noGlyph,
      ),
      MenuItem(
        'table-column-right',
        'Add column right',
        act(() => vm.insertTableColumn(i, col, left: false)),
        leading: _noGlyph,
      ),
      if (width > 1)
        MenuItem(
          'table-column-remove',
          'Remove column',
          act(() => vm.removeTableColumn(i, col)),
          leading: const MenuGlyph(MenuGlyphKind.trash),
        ),
    ]);
  }

  @override
  void hideRowMenu() {
    super.hideRowMenu();
    if (mounted && _target != null) setState(() => _target = null);
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final body = ProseTheme.of(context).bodyStyle(t);
    final vm = widget.vm, i = widget.index;
    final rows = tableRows(vm.doc.blocks[i].text);
    final width = rows.first.length;
    final editing = vm.cell?.block == i ? vm.cell : null;
    Widget cell(int r, int c) {
      final style = r == 0 ? body.copyWith(fontWeight: FontWeight.w600) : body;
      final Widget content;
      if (editing != null && editing.row == r && editing.col == c) {
        content = Focus(
          onKeyEvent: widget.onCellKey,
          child: TEditable(controller: vm.cellText, focusNode: widget.cellFocus, style: style),
        );
      } else {
        content = MarkdownInline(rows[r][c].replaceAll(r'\|', '|'), style: style);
      }
      final targeted = _target?.row == r || _target?.col == c;
      return GestureDetector(
        key: ValueKey('cell-$i-$r-$c'),
        behavior: HitTestBehavior.opaque,
        onTapUp: vm.writable
            ? (d) => HardwareKeyboard.instance.isControlPressed
                  ? _showMenu(d.globalPosition, r, c, rows.length, width) // the Mac's other right click
                  : vm.editCell(i, r, c)
            : null,
        onSecondaryTapUp: vm.writable ? (d) => _showMenu(d.globalPosition, r, c, rows.length, width) : null,
        child: MouseRegion(
          cursor: vm.writable ? SystemMouseCursors.text : MouseCursor.defer,
          child: Container(
            // The cell being edited; while a menu is open, its cell's row and column.
            color: (editing != null && editing.row == r && editing.col == c) || targeted ? t.hover : null,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
            child: content,
          ),
        ),
      );
    }

    return withRowMenu(
      id: 'table-menu',
      width: 230,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Padding(
          key: ValueKey('table-$i'),
          padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Table(
                border: TableBorder.all(color: t.border),
                defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                children: [
                  for (var r = 0; r < rows.length; r++)
                    TableRow(
                      decoration: r == 0 ? BoxDecoration(color: t.raised) : null,
                      children: [for (var c = 0; c < width; c++) cell(r, c)],
                    ),
                ],
              ),
              if (vm.writable)
                AnimatedOpacity(
                  duration: ThemeTokens.quick,
                  opacity: _hover || editing != null ? 1 : 0,
                  child: Padding(
                    padding: const EdgeInsets.only(top: ThemeTokens.s2),
                    child: Row(
                      children: [
                        TButton(
                          '+ Row',
                          key: ValueKey('table-add-row-$i'),
                          kind: ButtonKind.ghost,
                          onPressed: () => vm.addTableRow(i),
                        ),
                        const SizedBox(width: ThemeTokens.s2),
                        TButton(
                          '+ Column',
                          key: ValueKey('table-add-column-$i'),
                          kind: ButtonKind.ghost,
                          onPressed: () => vm.addTableColumn(i),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
