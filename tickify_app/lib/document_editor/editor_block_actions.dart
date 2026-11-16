// Blocks as things to grab: selecting, moving, copying, deleting and duplicating them; ticking tasks; editing table
// cells; inserting images and files.
part of 'document_editor_view_model.dart';

/// What can be done to whole blocks.
extension EditorBlockActions on DocumentEditorViewModel {
  /// Selects block [i] (with [extend], from the selection's anchor to [i]).
  void selectBlock(int i, {bool extend = false}) {
    if (i < 0 || i >= doc.blocks.length) return;
    if (active != null) deactivate();
    commitCell(notify: false);
    cell = null;
    final anchor = extend && _anchor != null ? _anchor! : i;
    _anchor = anchor;
    selected = (start: anchor < i ? anchor : i, end: anchor < i ? i : anchor);
    notifyListeners();
  }

  /// Moves the selection up or down a block on screen ([extend]: grows or shrinks it from its anchor instead).
  void moveSelection(int delta, {bool extend = false}) {
    final s = selected;
    if (s == null) return;
    final from = extend ? (s.start == _anchor ? s.end : s.start) : (delta < 0 ? s.start : s.end);
    final to = neighbour(from, delta);
    if (to < 0) return;
    if (extend) {
      final anchor = _anchor ?? from;
      selected = (start: anchor < to ? anchor : to, end: anchor < to ? to : anchor);
      notifyListeners();
    } else {
      selectBlock(to);
    }
  }

  /// Selects every block.
  void selectAll() {
    final v = visible;
    if (v.isEmpty) return;
    if (active != null) deactivate();
    _anchor = v.first;
    selected = (start: v.first, end: v.last);
    notifyListeners();
  }

  /// Clears the selection; the shell gets the keyboard back.
  void clearSelection() {
    if (selected == null) return;
    selected = null;
    _anchor = null;
    notifyListeners();
  }

  /// [r] grown to take in what is folded under its last block (it moves, copies and goes with its heading).
  BlockRange _whole(BlockRange r) => (start: r.start, end: sectionEnd(r.end));

  /// One undo step, then [change] to the document, then saving.
  void _change(MdDoc changed, {BlockRange? select}) {
    history.record(_snapshot(), EditKind.other, now: _clock());
    doc = changed;
    if (select != null) {
      selected = select;
      _anchor = select.start;
    }
    _sync();
    notifyListeners();
  }

  /// Deletes the selected blocks; the block after them (or before, at the end) is selected next.
  void deleteSelected() {
    final s = selected;
    if (s == null || !writable) return;
    final r = _whole(s);
    final changed = doc.removeRange(r.start, r.end);
    final next = changed.blocks.isEmpty ? null : r.start.clamp(0, changed.blocks.length - 1);
    if (next == null) {
      selected = null;
      _change(changed);
    } else {
      _change(changed, select: (start: next, end: next));
    }
  }

  /// Copies the selected blocks as Markdown ([cut]: and deletes them).
  Future<void> copySelected({bool cut = false}) async {
    final s = selected;
    if (s == null) return;
    final r = _whole(s);
    await copyText(doc.textOf(r.start, r.end));
    final n = r.end - r.start + 1;
    repository.notice.value = Notice('${cut ? 'Cut' : 'Copied'} $n block${n == 1 ? '' : 's'}');
    if (cut) deleteSelected();
  }

  /// Copies block [i] as Markdown (what its copy button does; read-only workspaces too).
  Future<void> copyBlock(int i) async {
    if (i < 0 || i >= doc.blocks.length) return;
    await copyText(doc.textOf(i, i));
    repository.notice.value = const Notice('Copied the block');
  }

  /// Copies the whole document as Markdown, as it is on screen (what is not saved yet included): its title and body,
  /// not its frontmatter.
  Future<void> copyAll() async {
    await copyText(doc.join().trim());
    repository.notice.value = const Notice('Copied the whole document');
  }

  /// Pastes the clipboard's Markdown as blocks after the selection, and selects them.
  Future<void> pasteBlocks() async {
    final s = selected;
    final pasted = await readClipboardText();
    if (s == null || pasted == null || !writable) return;
    final texts = [
      for (final b in splitBlocks(pasted.replaceAll('\r\n', '\n')).blocks)
        if (b.text.trim().isNotEmpty) b.text,
    ];
    if (texts.isEmpty) return;
    final at = _whole(s).end;
    _change(doc.insertAfter(at, texts), select: (start: at + 1, end: at + texts.length));
  }

  /// Puts a copy of the selected blocks after them, and selects the copy.
  void duplicateSelected() {
    final s = selected;
    if (s == null || !writable) return;
    final r = _whole(s);
    final texts = [for (var k = r.start; k <= r.end; k++) doc.blocks[k].text];
    _change(doc.insertAfter(r.end, texts), select: (start: r.end + 1, end: r.end + texts.length));
  }

  /// Moves the selected blocks one block up or down ([delta] -1 or 1), past a folded section as a whole.
  void moveSelected(int delta) {
    final s = selected;
    if (s == null || !writable) return;
    final r = _whole(s);
    final len = r.end - r.start + 1;
    if (delta < 0) {
      final before = neighbour(r.start, -1);
      if (before < 0) return;
      _change(doc.moveRange(r.start, r.end, before), select: (start: before, end: before + (s.end - s.start)));
    } else {
      final after = neighbour(s.end, 1);
      if (after < 0) return;
      final to = sectionEnd(after) - len + 1;
      _change(doc.moveRange(r.start, r.end, to), select: (start: to, end: to + (s.end - s.start)));
    }
  }

  /// Moves blocks [r] (dragged by a handle) to before the [beforeVisible]th block on screen (at the end when it is
  /// past the last), and selects them there.
  void moveBlocks(BlockRange r, int beforeVisible) {
    if (!writable) return;
    final whole = _whole(r);
    final v = visible;
    final target = beforeVisible < v.length ? v[beforeVisible] : doc.blocks.length;
    if (target >= whole.start && target <= whole.end + 1) return; // dropped where it already is
    final len = whole.end - whole.start + 1;
    final to = target > whole.end ? target - len : target;
    _change(doc.moveRange(whole.start, whole.end, to), select: (start: to, end: to + (r.end - r.start)));
  }

  /// A key while blocks are selected. Returns whether it was used.
  KeyEventResult onBlocksKey(LogicalKeyboardKey k, {bool meta = false, bool shift = false, bool alt = false}) {
    final s = selected;
    if (s == null) return KeyEventResult.ignored;
    if (meta) {
      switch (k) {
        case LogicalKeyboardKey.keyC:
          unawaited(copySelected());
        case LogicalKeyboardKey.keyX:
          unawaited(copySelected(cut: true));
        case LogicalKeyboardKey.keyV:
          unawaited(pasteBlocks());
        case LogicalKeyboardKey.keyD:
          duplicateSelected();
        case LogicalKeyboardKey.keyA:
          selectAll();
        case LogicalKeyboardKey.keyZ:
          shift ? redo() : undo();
        case LogicalKeyboardKey.arrowUp when shift:
          moveSelected(-1);
        case LogicalKeyboardKey.arrowDown when shift:
          moveSelected(1);
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    switch (k) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.keyK:
        alt && shift ? moveSelected(-1) : moveSelection(-1, extend: shift);
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.keyJ:
        alt && shift ? moveSelected(1) : moveSelection(1, extend: shift);
      case LogicalKeyboardKey.enter:
        activate(s.start);
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        deleteSelected();
      case LogicalKeyboardKey.escape:
        clearSelection();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Tasks and tables

  /// Ticks or unticks the [n]th task of block [i] (a click on its box in the rendered note).
  void toggleTaskAt(int i, int n) {
    if (!writable || i >= doc.blocks.length) return;
    final b = doc.blocks[i];
    final changed = toggleTask(b.text, n);
    if (changed != b.text) _change(doc.replace(i, [b.copyWith(text: changed)]));
  }

  /// Starts editing a table cell.
  void editCell(int block, int row, int col) {
    if (!writable) return;
    if (active != null) deactivate();
    commitCell(notify: false);
    selected = null;
    final rows = tableRows(doc.blocks[block].text);
    if (row >= rows.length || col >= rows[row].length) return;
    cell = (block: block, row: row, col: col);
    final value = rows[row][col].replaceAll(r'\|', '|');
    cellText.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    notifyListeners();
  }

  /// Writes the cell being edited into its table.
  void commitCell({bool notify = true}) {
    final c = cell;
    if (c == null || c.block >= doc.blocks.length) return;
    final b = doc.blocks[c.block];
    if (!isTable(b.text)) return;
    final changed = setCell(b.text, c.row, c.col, cellText.text);
    if (changed == b.text) return;
    history.record(_snapshot(), EditKind.other, now: _clock());
    doc = doc.replace(c.block, [b.copyWith(text: changed)]);
    _sync();
    if (notify) notifyListeners();
  }

  /// Stops editing the cell (written first).
  void closeCell() {
    commitCell(notify: false);
    cell = null;
    notifyListeners();
  }

  /// Moves to the next cell (Tab), the one before ([backward], Shift+Tab) or the one below ([down], Enter). Past the
  /// last cell, a row is added.
  void moveCell({bool backward = false, bool down = false}) {
    final c = cell;
    if (c == null) return;
    commitCell(notify: false);
    var rows = tableRows(doc.blocks[c.block].text);
    final width = rows.first.length;
    var row = c.row, col = c.col;
    if (down) {
      row++;
    } else if (backward) {
      col--;
      if (col < 0) {
        col = width - 1;
        row--;
      }
    } else {
      col++;
      if (col >= width) {
        col = 0;
        row++;
      }
    }
    if (row < 0) return;
    if (row >= rows.length) {
      addTableRow(c.block);
      rows = tableRows(doc.blocks[c.block].text);
    }
    editCell(c.block, row, col);
  }

  /// Adds an empty row at the end of table block [i].
  void addTableRow(int i) {
    final b = doc.blocks[i];
    _change(doc.replace(i, [b.copyWith(text: addRow(b.text))]));
  }

  /// Adds a column at the end of table block [i].
  void addTableColumn(int i) {
    final b = doc.blocks[i];
    _change(doc.replace(i, [b.copyWith(text: addColumn(b.text))]));
  }

  /// Changes table block [i] with [edit], after writing the cell being edited (wherever it is) and closing it.
  void _changeTable(int i, String Function(String table) edit) {
    if (!writable || i >= doc.blocks.length) return;
    if (cell != null) closeCell();
    final b = doc.blocks[i];
    final after = edit(b.text);
    if (after != b.text) _change(doc.replace(i, [b.copyWith(text: after)]));
  }

  /// Adds an empty row to table block [i] [above] or below row [row] (0 is the header: a row goes only below it).
  void insertTableRow(int i, int row, {required bool above}) {
    if (above && row == 0) return;
    _changeTable(i, (t) => addRow(t, after: above ? row - 1 : row));
  }

  /// Removes body row [row] of table block [i] (the header stays).
  void removeTableRow(int i, int row) => _changeTable(i, (t) => removeRow(t, row));

  /// Adds an empty column to table block [i], to the [left] or right of column [col].
  void insertTableColumn(int i, int col, {required bool left}) =>
      _changeTable(i, (t) => addColumn(t, at: left ? col : col + 1));

  /// Removes column [col] of table block [i] (its only column stays).
  void removeTableColumn(int i, int col) => _changeTable(i, (t) => removeColumn(t, col));

  /// Sets table block [i]'s column widths to [percents] of the text's width (null: they fit their content again).
  void sizeTableColumns(int i, List<double>? percents) => _changeTable(i, (t) => setTableWidths(t, percents));

  /// A key while editing a cell. Returns whether it was used.
  KeyEventResult onCellKey(LogicalKeyboardKey k, {bool shift = false}) {
    switch (k) {
      case LogicalKeyboardKey.tab:
        moveCell(backward: shift);
      case LogicalKeyboardKey.enter:
        moveCell(down: true);
      case LogicalKeyboardKey.escape:
        final block = cell?.block;
        closeCell();
        if (block != null) selectBlock(block);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Images and files

  /// Where this note's attachments go: an `attachments` folder beside it.
  String get attachmentFolder => p.posix.join(p.posix.dirname(path), 'attachments');

  /// Asks for an image and inserts it.
  Future<void> insertImage() async {
    final file = await pickImage();
    if (file != null) await attachFile(file);
  }

  /// Copies the file at [source] next to the note and inserts it: an image is shown, anything else is a link. With
  /// [beforeVisible] (a drop), it goes before that block on screen; else at the caret or after the selection.
  Future<void> attachFile(String source, {int? beforeVisible}) async {
    final bytes = await File(source).readAsBytes();
    await attachBytes(p.basename(source), bytes, beforeVisible: beforeVisible);
  }

  /// Saves [bytes] as attachment [name] next to the note and inserts it (see [attachFile]).
  Future<void> attachBytes(String name, List<int> bytes, {int? beforeVisible}) async {
    final rel = await repository.addAttachment(attachmentFolder, name, bytes);
    final ws = repository.workspace;
    if (rel == null || ws == null) return;
    final base = p.posix.basename(rel);
    final unique = ws.otherPaths.where((o) => p.posix.basename(o) == base).length == 1;
    final image = const {
      '.png',
      '.jpg',
      '.jpeg',
      '.gif',
      '.webp',
      '.heic',
      '.svg',
    }.contains(p.extension(base).toLowerCase());
    final link = '${image ? '!' : ''}[[${unique ? base : rel}]]';
    if (active != null && beforeVisible == null) {
      final at = text.selection.isValid ? text.selection.baseOffset : text.text.length;
      _transform(applySlash(text.value, at, InsertBlock(link, link.length, thenParagraph: true)));
      return;
    }
    final v = visible;
    final int after;
    if (beforeVisible != null) {
      after = beforeVisible <= 0 || v.isEmpty ? -1 : v[(beforeVisible - 1).clamp(0, v.length - 1)];
    } else {
      after = selected?.end ?? (doc.blocks.isEmpty ? -1 : doc.blocks.length - 1);
    }
    if (active != null) deactivate();
    _change(doc.insertAfter(after, [link]), select: (start: after + 1, end: after + 1));
  }
}
