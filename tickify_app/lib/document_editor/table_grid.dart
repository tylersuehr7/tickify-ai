// A Markdown table drawn as a grid whose cells are edited in place.
part of 'document_editor.dart';

/// Table block [index] as a grid: click a cell to edit it (Tab, Shift+Tab and Enter move on; Esc stops), and add rows
/// and columns with the buttons below. Its Markdown source is still there: select the block and press Enter.
class _TableGrid extends StatefulWidget {
  const _TableGrid({required this.vm, required this.index, required this.cellFocus, required this.onCellKey});
  final DocumentEditorViewModel vm;
  final int index;
  final FocusNode cellFocus;
  final FocusOnKeyEventCallback onCellKey;

  @override
  State<_TableGrid> createState() => _TableGridState();
}

class _TableGridState extends State<_TableGrid> {
  var _hover = false;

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
      return GestureDetector(
        key: ValueKey('cell-$i-$r-$c'),
        behavior: HitTestBehavior.opaque,
        onTap: vm.writable ? () => vm.editCell(i, r, c) : null,
        child: MouseRegion(
          cursor: vm.writable ? SystemMouseCursors.text : MouseCursor.defer,
          child: Container(
            color: editing != null && editing.row == r && editing.col == c ? t.hover : null,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
            child: content,
          ),
        ),
      );
    }

    return MouseRegion(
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
    );
  }
}
