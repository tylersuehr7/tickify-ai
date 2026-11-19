import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/widgets/path_bar.dart' show SaveState;
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../documents/document_rules.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import 'edit_history.dart';
import 'editing_rules.dart';
import 'link_suggestions.dart';
import 'live_preview.dart';
import 'markdown_blocks.dart';
import 'slash_commands.dart';
import 'table_rules.dart';

part 'editor_block_actions.dart';
part 'editor_saving.dart';

/// The menu open over the block being edited: `/` commands or `[[` links, with what has been typed after it from
/// [start].
sealed class EditorMenu {
  const EditorMenu(this.start, this.query);

  /// Where the typed query starts in the block.
  final int start;

  /// What has been typed.
  final String query;
}

/// The `/` command menu.
final class SlashMenu extends EditorMenu {
  /// Creates the menu state.
  const SlashMenu(super.start, super.query);
}

/// The `[[` link menu.
final class LinkMenu extends EditorMenu {
  /// Creates the menu state.
  const LinkMenu(super.start, super.query);
}

/// Where the keyboard belongs: the block being edited, the selected blocks, a table cell, or the shell.
enum EditorFocus {
  /// Typing in a block.
  text,

  /// Blocks are selected (arrows, Delete, ⌘C…).
  blocks,

  /// Typing in a table cell.
  cell,

  /// Nothing: the shell has the keyboard.
  none,
}

/// Blocks [start] to [end] of the document, inclusive.
typedef BlockRange = ({int start, int end});

/// A table cell being edited: in block [block], row [row] (0 is the header), column [col].
typedef TableCellRef = ({int block, int row, int col});

/// What a document editor does (see `DocEditor`): the note's body as blocks, the one being edited, selected blocks,
/// the `/` and `[[` menus, folded headings, a table cell being edited, undo and redo across the whole document, and
/// saving as you type without ever overwriting someone else's change.
///
/// Only the body is written, and blocks that were not touched stay byte for byte as they were (F-36).
class DocumentEditorViewModel extends ChangeNotifier {
  /// Opens the note at [path]. [clock] times typing for undo steps (fixed in tests).
  DocumentEditorViewModel({
    required this.repository,
    required this.nav,
    required this.path,
    this.showTitle = true,
    this.ownsUndo = false,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    final n = _note;
    if (n != null) {
      _latest = noteBodyText(n);
      doc = splitBlocks(_latest);
      _hash = n.hash;
    }
    text.addListener(_onText);
    repository.addListener(_onRepository);
    if (n != null && writable && isBlankBody(_latest)) openTail();
  }

  /// The workspace.
  final WorkspaceRepository repository;

  /// Whether ⌘Z on this page is the document's alone (a document's own page): with nothing left to undo it stops,
  /// rather than going on to undo edits made elsewhere in the workspace. A project's overview and a milestone share
  /// their page with properties, whose ⌘Z goes on.
  final bool ownsUndo;

  /// Navigation (links).
  final Nav nav;

  /// The note's workspace-relative path.
  final String path;

  /// Whether the note's own `# Title` (and a `**Project:**` line under it) is shown.
  final bool showTitle;

  final DateTime Function() _clock;

  /// The text of the block being edited.
  final text = LivePreviewController();

  /// The text of the table cell being edited.
  final cellText = TextEditingController();

  /// Undo and redo.
  final history = EditHistory();

  /// The body, as blocks.
  MdDoc doc = const MdDoc('', []);

  /// The block being edited, if any.
  int? active;

  /// The selected blocks, if any.
  BlockRange? selected;
  int? _anchor;

  /// The table cell being edited, if any.
  TableCellRef? cell;

  /// The open menu, if any, and its highlighted row.
  EditorMenu? menu;

  /// The highlighted row of [menu].
  int menuIndex = 0;

  /// The commands [menu] shows when it is a [SlashMenu].
  List<SlashCommand> slashItems = const [];

  /// The links [menu] shows when it is a [LinkMenu].
  List<LinkSuggestion> linkItems = const [];

  /// Where a dismissed menu started (Esc), so it stays closed while typing on.
  int? _dismissed;

  final _folded = <String>{};

  TextEditingValue _last = TextEditingValue.empty;
  var _quiet = false;
  var _disposed = false;

  /// How saving is going.
  SaveState status = SaveState.saved;

  /// The file changed on disk while something here was unsaved: theirs or mine?
  bool external = false;

  /// The hash of the note the text was read from (the base of the next save).
  String? _hash;

  /// The latest body, kept apart from the blocks so a save after dispose still has it.
  var _latest = '';
  var _dirty = false;
  var _saving = false;
  Timer? _debounce;

  /// The title block's text when it was entered: leaving it changed renames the file ([_leaveTitle]).
  String? _titleEntered;
  Future<void> _renaming = Future.value();

  /// Done when a rename started by leaving the title has landed.
  Future<void> get idle => _renaming;

  Note? get _note => repository.workspace?.notes[path];

  /// Whether the note exists in the open workspace.
  bool get exists => _note != null;

  /// Whether this note can be edited: the workspace is writable, and it is not a document in a final status (F-34).
  bool get writable {
    final ws = repository.workspace;
    return ws != null && ws.info.writable && !isFinalDocument(ws, path);
  }

  /// Sets this document's status (F-34), writing what is unsaved first: once final, it can't be written.
  Future<ApplyResult> setStatus(String status) async {
    await save();
    return repository.apply(SetDocumentStatus(path, status));
  }

  /// Makes a new version of this document (F-35): it keeps this path, so the page stays on it (the version before
  /// moves to `<name> <version>`).
  Future<ApplyResult> newVersion({required bool major}) async {
    final r = await repository.apply(NewDocumentVersion(path, major: major));
    if (r is Applied) nav.go(DocTarget(path));
    return r;
  }

  /// Where the keyboard belongs.
  EditorFocus get focus => cell != null
      ? EditorFocus.cell
      : active != null
      ? EditorFocus.text
      : selected != null
      ? EditorFocus.blocks
      : EditorFocus.none;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    text.removeListener(_onText);
    repository.removeListener(_onRepository);
    if (active == 0) _leaveTitle();
    if (_dirty && !external) unawaited(save());
    text.dispose();
    cellText.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Which blocks show

  /// Whether block [i] stays out of sight: the note's own title and the `**Project:**` line under it.
  bool hidden(int i) {
    if (showTitle || doc.blocks.isEmpty) return false;
    final titled = RegExp(r'^# [^\n]*$').hasMatch(doc.blocks.first.text);
    if (i == 0) return titled;
    return titled && i == 1 && doc.blocks[1].text.startsWith('**Project:**');
  }

  /// Whether block [i] is the note's title: a `#` heading as its first block (format/v2.md F-8), drawn at the title size.
  bool isTitle(int i) => i == 0 && doc.blocks.isNotEmpty && RegExp(r'^# [^\n]*$').hasMatch(doc.blocks.first.text);

  /// The heading level of block [i] (from its first line), or null when it is not a heading.
  int? headingLevel(int i) {
    final m = RegExp(r'^(#{1,6})\s').firstMatch(doc.blocks[i].text);
    return m?[1]!.length;
  }

  String _foldKey(int i) => doc.blocks[i].text.split('\n').first;

  /// Whether heading block [i] is folded (the blocks under it are out of sight).
  bool isFolded(int i) => headingLevel(i) != null && _folded.contains(_foldKey(i));

  /// Whether heading block [i] has anything under it to fold.
  bool canFold(int i) => headingLevel(i) != null && sectionEnd(i, always: true) > i;

  /// The last block under heading [i] (up to the next heading of its level or higher), when it is folded or
  /// [always]; [i] itself otherwise.
  int sectionEnd(int i, {bool always = false}) {
    final level = headingLevel(i);
    if (level == null || (!always && !isFolded(i))) return i;
    var k = i + 1;
    while (k < doc.blocks.length && !((headingLevel(k) ?? 99) <= level)) {
      k++;
    }
    return k - 1;
  }

  /// Folds or unfolds heading block [i].
  void toggleFold(int i) {
    final key = _foldKey(i);
    if (!_folded.remove(key)) _folded.add(key);
    if (active case final a? when a > i && a <= sectionEnd(i)) deactivate();
    notifyListeners();
  }

  /// The blocks on screen, in order: not hidden, not under a folded heading.
  List<int> get visible {
    final out = <int>[];
    var foldedBelow = 0; // the level of the folded heading whose section we are in, or 0
    for (var i = 0; i < doc.blocks.length; i++) {
      final level = headingLevel(i);
      if (foldedBelow > 0) {
        if (level == null || level > foldedBelow) continue;
        foldedBelow = 0;
      }
      if (!hidden(i)) out.add(i);
      if (level != null && _folded.contains(_foldKey(i))) foldedBelow = level;
    }
    return out;
  }

  /// The block on screen before (or after, [d] = 1) block [i], or -1.
  int neighbour(int i, int d) {
    final v = visible;
    final k = v.indexOf(i);
    if (k < 0) return -1;
    final to = k + d;
    return to < 0 || to >= v.length ? -1 : v[to];
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Editing a block

  /// Starts editing block [i], with the caret at [caret] (null: the end).
  void activate(int i, {int? caret}) {
    if (!writable || i < 0 || i >= doc.blocks.length) return;
    commitCell(notify: false);
    cell = null;
    final target = _prune(i);
    if (active == 0 && target != 0) _leaveTitle();
    if (target == 0 && active != 0 && isTitle(0)) _titleEntered = doc.blocks[0].text;
    final t = doc.blocks[target].text;
    _setText(
      TextEditingValue(
        text: t,
        selection: TextSelection.collapsed(offset: (caret ?? t.length).clamp(0, t.length)),
      ),
    );
    active = target;
    selected = null;
    menu = null;
    notifyListeners();
  }

  /// Stops editing; the shell gets the keyboard back.
  void deactivate() {
    if (active == null) return;
    if (active == 0) _leaveTitle();
    _prune(0);
    active = null;
    menu = null;
    notifyListeners();
  }

  /// Esc while typing: stops editing and selects the block, so arrows, Delete and ⌘C act on blocks.
  void selectActiveBlock() {
    final a = active;
    if (a == null) return;
    final empty = doc.blocks[a].text.isEmpty;
    deactivate();
    if (!empty && a < doc.blocks.length) selectBlock(a);
  }

  /// Leaves the active block. An empty one is dropped (in Markdown it would only be extra blank lines), and the
  /// document is back to exactly what it was around it. [keep] is a block index to follow through the removal;
  /// returns where it is afterwards.
  int _prune(int keep) {
    final a = active;
    if (a == null || a == keep || a >= doc.blocks.length || doc.blocks[a].text.isNotEmpty) return keep;
    doc = doc.remove(a);
    _sync();
    return keep > a ? keep - 1 : keep;
  }

  /// Adds an empty block at the end (after a blank line) and starts editing it. It takes over the document's closing
  /// whitespace, so typing into it keeps the file's last line ending, and leaving it empty changes nothing.
  void openTail() {
    if (!writable) return;
    if (doc.blocks.isNotEmpty && doc.blocks.last.text.isEmpty) {
      activate(doc.blocks.length - 1);
      return;
    }
    commitCell(notify: false);
    cell = null;
    if (active != null) {
      if (active == 0) _leaveTitle();
      _prune(-1);
      active = null;
    }
    final blocks = [...doc.blocks];
    final closing = blocks.isEmpty ? '' : blocks.last.gap;
    if (blocks.isNotEmpty && '\n'.allMatches(closing).length < 2) {
      blocks[blocks.length - 1] = blocks.last.copyWith(gap: '\n\n');
    }
    blocks.add(MdBlock('', closing));
    doc = MdDoc(doc.lead, blocks);
    activate(blocks.length - 1);
  }

  /// Sets the editing text without treating it as typing.
  void _setText(TextEditingValue v) {
    _quiet = true;
    text.value = v;
    _quiet = false;
    _last = v;
  }

  EditorSnapshot _snapshot([TextSelection? selection]) => (
    doc: doc,
    active: active,
    selection: selection ?? (active == null ? const TextSelection.collapsed(offset: 0) : text.selection),
  );

  void _onText() {
    if (_quiet) return;
    final before = _last;
    var now = text.value;
    _last = now;
    if (now.text != before.text && active != null) {
      final grew = now.text.length > before.text.length && now.selection.isValid && before.selection.isValid;
      final typed = grew
          ? now.text.substring(
              before.selection.start.clamp(0, now.text.length),
              now.selection.baseOffset.clamp(0, now.text.length),
            )
          : '';
      history.record(_snapshot(before.selection), EditKind.typing, now: _clock(), typed: typed);
      if (closeWikilink(before, now) case final closed?) {
        _setText(closed);
        now = closed;
      }
      _applyBlockText(now);
    }
    _updateMenu();
  }

  /// Applies a key rule's result [v] to the block being edited, as one undo step.
  void _transform(TextEditingValue v) {
    if (active == null) return;
    history.record(_snapshot(), EditKind.other, now: _clock());
    _setText(v);
    _applyBlockText(v);
    _updateMenu();
    notifyListeners();
  }

  /// The active block's text is now [v]: a blank line splits it into blocks (the caret's one stays active).
  void _applyBlockText(TextEditingValue v) {
    final a = active!;
    final caret = v.selection.isValid ? v.selection.baseOffset : v.text.length;
    final pieces = splitEdited(v.text, doc.blocks[a].gap);
    doc = doc.replace(a, [for (final piece in pieces) piece.block]);
    if (pieces.length > 1) {
      var k = 0;
      for (final (i, piece) in pieces.indexed) {
        if (piece.start <= caret) k = i;
      }
      final piece = pieces[k];
      final offset = (caret - piece.start).clamp(0, piece.block.text.length);
      _setText(
        TextEditingValue(
          text: piece.block.text,
          selection: TextSelection.collapsed(offset: offset),
        ),
      );
      active = a + k;
      notifyListeners();
    }
    _sync();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // The / and [[ menus

  List<SlashCommand> get _commands {
    final ws = repository.workspace;
    final project = ws?.projects.values.where((pr) => path.startsWith('${pr.folder}/')).firstOrNull;
    // An embedded project README lists the project's issues (see embeds.dart).
    return slashCommands(boardPath: project == null ? null : '${project.folder}/README|${project.id}');
  }

  /// How many rows the open menu has.
  int get menuLength => switch (menu) {
    SlashMenu() => slashItems.length,
    LinkMenu() => linkItems.length,
    null => 0,
  };

  void _updateMenu() {
    final v = text.value;
    EditorMenu? next;
    if (active != null) {
      if (wikilinkQuery(v) case final q?) {
        next = LinkMenu(q.start, q.query);
      } else if (slashQuery(v) case final q?) {
        next = SlashMenu(q.start, q.query);
      }
    }
    if (next != null && next.start == _dismissed) next = null;
    if (menuAt(v) != _dismissed) _dismissed = null; // what was dismissed is gone: a new menu may open there
    final same = next?.runtimeType == menu?.runtimeType && next?.start == menu?.start && next?.query == menu?.query;
    if (same) return;
    menu = next;
    menuIndex = 0;
    final ws = repository.workspace;
    slashItems = next is SlashMenu ? matchCommands(_commands, next.query) : const [];
    linkItems = next is LinkMenu && ws != null ? linkSuggestions(ws, next.query, fromPath: path) : const [];
    notifyListeners();
  }

  /// Where a menu would start at [v]'s caret, if one would.
  int? menuAt(TextEditingValue v) => wikilinkQuery(v)?.start ?? slashQuery(v)?.start;

  /// Closes the menu (Esc); it stays closed until a new one starts.
  void dismissMenu() {
    _dismissed = menu?.start;
    menu = null;
    notifyListeners();
  }

  /// Moves the menu's highlight by [delta], wrapping.
  void moveMenu(int delta) {
    final n = menuLength;
    if (n == 0) return;
    menuIndex = (menuIndex + delta) % n;
    if (menuIndex < 0) menuIndex += n;
    notifyListeners();
  }

  /// Highlights row [k] of the open menu (the pointer is over it).
  void highlightMenu(int k) {
    if (k == menuIndex || k < 0 || k >= menuLength) return;
    menuIndex = k;
    notifyListeners();
  }

  /// Chooses row [k] of the open menu.
  void chooseMenuItem(int k) {
    final m = menu;
    if (m == null || active == null) return;
    switch (m) {
      case SlashMenu(:final start):
        if (k >= slashItems.length) return;
        final command = slashItems[k];
        if (command.action case final action?) {
          _transform(applySlash(text.value, start, action));
        } else {
          _transform(applySlash(text.value, start, const InsertText('', 0)));
          if (command.id == SlashCommand.image) unawaited(insertImage());
        }
      case LinkMenu(:final start):
        if (k >= linkItems.length) return;
        _transform(completeWikilink(text.value, start, linkItems[k].link));
    }
    menu = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Keys while typing

  /// A key while typing in a block. Returns whether it was used; anything else goes to the text field.
  KeyEventResult onEditingKey(LogicalKeyboardKey k, {bool meta = false, bool shift = false, bool alt = false}) {
    final a = active;
    if (a == null) return KeyEventResult.ignored;
    if (menu != null && !meta) {
      switch (k) {
        case LogicalKeyboardKey.arrowDown:
          moveMenu(1);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowUp:
          moveMenu(-1);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.enter || LogicalKeyboardKey.tab when menuLength > 0:
          chooseMenuItem(menuIndex);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.escape:
          dismissMenu();
          return KeyEventResult.handled;
        default:
      }
    }
    if (k == LogicalKeyboardKey.escape) {
      selectActiveBlock();
      return KeyEventResult.handled;
    }
    final v = text.value;
    if (meta) {
      switch (k) {
        case LogicalKeyboardKey.keyS:
          unawaited(save());
        case LogicalKeyboardKey.keyZ:
          shift ? redo() : undo();
        case LogicalKeyboardKey.keyB:
          _transform(wrapSelection(v, '**'));
        case LogicalKeyboardKey.keyI:
          _transform(wrapSelection(v, '*'));
        case LogicalKeyboardKey.keyE:
          _transform(wrapSelection(v, '`'));
        case LogicalKeyboardKey.keyX when shift:
          _transform(wrapSelection(v, '~~'));
        case LogicalKeyboardKey.keyK:
          _transform(insertLink(v));
        case LogicalKeyboardKey.keyV:
          unawaited(paste());
        default:
          return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter && !shift && !alt) {
      final next = continueOnEnter(v);
      if (next == null) return KeyEventResult.ignored;
      _transform(next);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab) {
      final next = indentItems(v, outdent: shift);
      if (next != null) _transform(next);
      return KeyEventResult.handled; // never moves focus out of the document
    }
    final sel = v.selection;
    if (!sel.isValid || !sel.isCollapsed || shift || alt) return KeyEventResult.ignored;
    final t = v.text, at = sel.baseOffset;
    if (k == LogicalKeyboardKey.arrowUp && !t.substring(0, at).contains('\n')) {
      final to = neighbour(a, -1);
      if (to >= 0) activate(to);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown && !t.substring(at).contains('\n')) {
      final to = neighbour(a, 1);
      if (to >= 0) activate(to, caret: 0);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace && at == 0) {
      final to = neighbour(a, -1);
      if (to < 0) return KeyEventResult.handled;
      history.record(_snapshot(), EditKind.other, now: _clock());
      final before = doc.blocks[to].text, here = doc.blocks[a].text;
      final joined = before.isEmpty || here.isEmpty ? '$before$here' : '$before\n$here';
      // The previous block takes this one's text and gap (the document's end, if this was the last block).
      final gap = doc.blocks[a].gap;
      doc = doc.replace(a, const []);
      doc = doc.replace(to, [MdBlock(joined, gap)]);
      _sync();
      active = null;
      activate(to, caret: before.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Pastes the clipboard: an image (with no text beside it) is saved next to the note and inserted; a URL over
  /// selected text links it; other text goes in at the caret (blank lines in it make blocks).
  Future<void> paste() async {
    final pasted = await readClipboardText();
    if (pasted == null || pasted.isEmpty) {
      final image = await readClipboardImage();
      if (image != null) await attachBytes('Pasted image.png', image);
      return;
    }
    if (active == null) return;
    final v = text.value;
    final clean = pasted.replaceAll('\r\n', '\n');
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    _transform(
      pasteAsLink(v, clean) ??
          TextEditingValue(
            text: v.text.replaceRange(sel.start, sel.end, clean),
            selection: TextSelection.collapsed(offset: sel.start + clean.length),
          ),
    );
  }

  /// A key while nothing is being typed or selected (the shell asks first): E edits the first block, ⌘Z and ⇧⌘Z
  /// undo and redo document changes.
  KeyEventResult onIdleKey(LogicalKeyboardKey k, {bool meta = false, bool shift = false}) {
    if (meta && k == LogicalKeyboardKey.keyZ && (shift ? history.canRedo : history.canUndo)) {
      shift ? redo() : undo();
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.keyZ && ownsUndo) {
      // What was about this document (its status, a new version) is its own to take back; anything further is not.
      if (repository.stepIsAbout(path, redo: shift)) return KeyEventResult.ignored;
      repository.notice.value = Notice('Nothing more to ${shift ? 'redo' : 'undo'} in this document');
      return KeyEventResult.handled;
    }
    if (!meta && k == LogicalKeyboardKey.keyE && writable && exists && active == null) {
      final first = visible.firstOrNull;
      first == null ? openTail() : activate(first);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Undo

  /// Undoes the last change to the document, wherever it was.
  void undo() => _restore(history.undo(_snapshot()));

  /// Redoes the last undone change.
  void redo() => _restore(history.redo(_snapshot()));

  void _restore(EditorSnapshot? s) {
    if (s == null) return;
    doc = s.doc;
    menu = null;
    cell = null;
    final a = s.active;
    if (a != null && a < doc.blocks.length && writable) {
      final t = doc.blocks[a].text;
      final sel = s.selection;
      active = a;
      selected = null;
      _setText(
        TextEditingValue(
          text: t,
          selection: TextSelection(
            baseOffset: sel.baseOffset.clamp(0, t.length),
            extentOffset: sel.extentOffset.clamp(0, t.length),
          ),
        ),
      );
    } else {
      active = null;
    }
    _sync();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Links

  /// The workspace-relative path [target] (a wikilink's target) leads to, if any.
  String? resolve(String target) {
    final r = repository.workspace?.resolver.resolve(target.split('#').first.split('|').first);
    return r is Resolved ? r.path : null;
  }

  /// Opens what [target] leads to.
  void followLink(String target) {
    final ws = repository.workspace, to = resolve(target);
    if (ws != null && to != null) nav.go(targetForPath(ws, to));
  }

  /// Makes the document an unresolved link [target] names, next to this note (in its library folder, or else where a
  /// new document goes from here), and opens it.
  Future<void> createLinkedDocument(String target) async {
    final ws = repository.workspace;
    if (ws == null || !writable) return;
    final title = sanitizeTitle(target.split('|').first.split('#').first.split('/').last);
    if (title.isEmpty) return;
    final beside = isLibraryPath(path);
    final folder = beside ? p.posix.dirname(path) : defaultDocumentFolder(ws, nav.current);
    if (folder == null) return;
    final r = await repository.apply(CreateDocument(folder, title));
    final made = '$folder/$title.md';
    if (r is Applied && repository.workspace?.notes[made] != null) nav.go(DocTarget(made));
  }
}
