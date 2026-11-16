// A Markdown table drawn as a grid whose cells are edited in place.
part of 'document_editor.dart';

/// Table block [index] as a grid: click a cell to edit it (Tab, Shift+Tab and Enter move on; Esc stops), and add rows
/// and columns with the buttons below. Right click (or Control-click) a cell for its row's and column's menu: add a
/// row above or below, a column left or right, or remove either. Columns fit their content (long text wraps; a table
/// wider than the page scrolls sideways). Drag the border between two columns to share their room differently (the
/// table keeps its width), or the last one's to widen the table; the file keeps the widths (see [tableWidths]).
/// Double-click a border, or "Fit columns to content", to go back. Its Markdown source is still
/// there: select the block and press Enter.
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
  List<double>? _dragging; // the columns' widths while a border is dragged (written when it is let go)
  int? _resizer; // the border under the pointer or being dragged

  /// Writes the dragged widths as shares of [available], the text's width.
  void _endDrag(double available) {
    final w = _dragging;
    setState(() => _dragging = null);
    if (w != null) widget.vm.sizeTableColumns(widget.index, [for (final x in w) x / available * 100]);
  }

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
      if (tableWidths(vm.doc.blocks[i].text) != null) ...[
        const MenuDivider(),
        MenuItem(
          'table-fit-columns',
          'Fit columns to content',
          act(() => vm.sizeTableColumns(i, null)),
          leading: _noGlyph,
        ),
      ],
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
          // Long text wraps in its column, as it reads.
          child: TEditable(controller: vm.cellText, focusNode: widget.cellFocus, style: style, maxLines: null),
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
              LayoutBuilder(
                builder: (context, box) {
                  final available = box.maxWidth;
                  final text = vm.doc.blocks[i].text;
                  final widths =
                      _dragging ??
                      tableColumnWidths(
                        natural: [
                          for (var c = 0; c < width; c++)
                            [
                                  for (var r = 0; r < rows.length; r++)
                                    _oneLine(rows[r][c], r == 0 ? body.copyWith(fontWeight: FontWeight.w600) : body),
                                ].fold(0.0, (a, b) => a > b ? a : b) +
                                ThemeTokens.s3 * 2 +
                                2,
                        ],
                        available: available,
                        percents: tableWidths(text),
                      );
                  final grid = Stack(
                    children: [
                      Table(
                        border: TableBorder.all(color: t.border),
                        columnWidths: {for (var c = 0; c < width; c++) c: FixedColumnWidth(widths[c])},
                        children: [
                          for (var r = 0; r < rows.length; r++)
                            TableRow(
                              decoration: r == 0 ? BoxDecoration(color: t.raised) : null,
                              children: [for (var c = 0; c < width; c++) cell(r, c)],
                            ),
                        ],
                      ),
                      // Each column's right border: drag to size it; double-click to fit the columns to content.
                      if (vm.writable)
                        for (var c = 0, x = 0.0; c < width; x += widths[c], c++)
                          Positioned(
                            left: x + widths[c] - 4,
                            top: 0,
                            bottom: 0,
                            width: 8,
                            child: MouseRegion(
                              cursor: SystemMouseCursors.resizeColumn,
                              onEnter: (_) => setState(() => _resizer = c),
                              onExit: (_) => _dragging == null ? setState(() => _resizer = null) : null,
                              child: GestureDetector(
                                key: ValueKey('table-resize-$i-$c'),
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart: (_) => setState(() {
                                  _resizer = c;
                                  _dragging = [...widths];
                                }),
                                onHorizontalDragUpdate: (d) => setState(() {
                                  final w = _dragging ??= [...widths];
                                  if (c + 1 < w.length) {
                                    // Between two columns: one gives the other what it takes, so the table keeps its
                                    // width (and stays on the page).
                                    final dx = d.delta.dx.clamp(_minColumn - w[c], w[c + 1] - _minColumn);
                                    w[c] += dx;
                                    w[c + 1] -= dx;
                                  } else {
                                    // The last column's: the table itself gets wider or narrower.
                                    w[c] = (w[c] + d.delta.dx).clamp(_minColumn, available * 3);
                                  }
                                }),
                                onHorizontalDragEnd: (_) => _endDrag(available),
                                onHorizontalDragCancel: () => setState(() => _dragging = null),
                                onDoubleTap: tableWidths(text) == null ? null : () => vm.sizeTableColumns(i, null),
                                child: Center(
                                  child: AnimatedContainer(
                                    duration: ThemeTokens.quick,
                                    width: 2,
                                    color: _resizer == c ? t.accent : const Color(0x00000000),
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  );
                  // Wider than the page (narrow columns, or set wider): it scrolls sideways rather than run off it.
                  final total = widths.fold(0.0, (a, b) => a + b);
                  return total <= available + .5
                      ? grid
                      : SingleChildScrollView(
                          key: ValueKey('table-scroll-$i'),
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(width: total, child: grid),
                        );
                },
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

/// The least a column is drawn, so a word or two always fits.
const _minColumn = 72.0;

/// How wide [markdown] is on one line in [style]: its text without the marks (`**`, `` ` ``, link brackets).
double _oneLine(String markdown, TextStyle style) {
  final text = markdown
      .replaceAll(r'\|', '|')
      .replaceAllMapped(RegExp(r'\[\[([^\]|]*\|)?([^\]]*)\]\]'), (m) => m[2]!)
      .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
      .replaceAll(RegExp(r'[*_`~]'), '');
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final w = painter.width;
  painter.dispose();
  return w;
}
