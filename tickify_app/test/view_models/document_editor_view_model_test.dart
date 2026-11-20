import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show KeyEventResult;
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/document_editor/document_editor_view_model.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// The document editor's model, checked against the bytes on disk: only what was edited changes.
void main() {
  final opened = Opened();
  final copyText0 = copyText, readText0 = readClipboardText, readImage0 = readClipboardImage;
  var clipboard = '';
  setUp(() {
    copyText = (t) async => clipboard = t;
    readClipboardText = () async => clipboard;
    readClipboardImage = () async => null;
  });
  tearDown(() async {
    copyText = copyText0;
    readClipboardText = readText0;
    readClipboardImage = readImage0;
    await opened.dispose();
  });

  // A pod document starts in Draft, at 1.0 (F-34, F-35).
  const head =
      '---\nstatus: Draft\nversion: "1.0"\ncreated: 2026-11-11T12:00:00+00:00\nupdated: 2026-11-11T12:00:00+00:00\n---\n\n';
  const path = 'Pods/ORB/Library/Plan.md';

  /// A document [body] (under its `# Plan` heading) in a fresh workspace, and an editor on it.
  Future<({DocumentEditorViewModel vm, String ws, Nav nav})> editing(String body) async {
    final (:repository, :nav, :ws) = await opened.fixture();
    repository.clock = Clock.fixed(DateTime.parse('2026-11-11T12:00:00Z'));
    final r = await repository.apply(CreateDocument('Pods/ORB/Library', 'Plan', body: body));
    expect(r, isA<Applied>());
    var t = DateTime(2026, 11, 11, 12);
    final vm = DocumentEditorViewModel(
      repository: repository,
      nav: nav,
      path: path,
      clock: () => t = t.add(const Duration(seconds: 5)), // every keystroke its own undo step
    );
    addTearDown(vm.dispose);
    return (vm: vm, ws: ws, nav: nav);
  }

  String file(String ws) => File('$ws/$path').readAsStringSync();

  /// Types [text] at the caret of the block being edited, as the text field would.
  void type(DocumentEditorViewModel vm, String text) {
    final v = vm.text.value;
    final at = v.selection.baseOffset;
    vm.text.value = TextEditingValue(
      text: v.text.replaceRange(at, v.selection.extentOffset, text),
      selection: TextSelection.collapsed(offset: at + text.length),
    );
  }

  KeyEventResult key(
    DocumentEditorViewModel vm,
    LogicalKeyboardKey k, {
    bool meta = false,
    bool shift = false,
    bool alt = false,
  }) => vm.focus == EditorFocus.blocks
      ? vm.onBlocksKey(k, meta: meta, shift: shift, alt: alt)
      : vm.onEditingKey(k, meta: meta, shift: shift, alt: alt);

  test('Enter continues a list, Tab nests the item, ⌘B bolds; only that block is written', () async {
    final (:vm, :ws, nav: _) = await editing('Intro.\n\n- one');
    vm.activate(2);
    key(vm, LogicalKeyboardKey.enter);
    type(vm, 'two');
    key(vm, LogicalKeyboardKey.tab);
    vm.text.selection = const TextSelection(baseOffset: 10, extentOffset: 13);
    key(vm, LogicalKeyboardKey.keyB, meta: true);
    expect(vm.text.text, '- one\n  - **two**');
    await vm.save();
    expect(file(ws), '$head# Plan\n\nIntro.\n\n- one\n  - **two**\n');
  });

  test('an empty item ends the list and starts a paragraph block', () async {
    final (:vm, :ws, nav: _) = await editing('- one');
    vm.activate(1);
    key(vm, LogicalKeyboardKey.enter); // "- one\n- "
    key(vm, LogicalKeyboardKey.enter); // ends the list
    expect(vm.active, 2);
    type(vm, 'After.');
    await vm.save();
    expect(file(ws), '$head# Plan\n\n- one\n\nAfter.\n');
  });

  test('undo works across blocks; redo brings it back', () async {
    final (:vm, :ws, nav: _) = await editing('A\n\nB');
    vm.activate(1);
    type(vm, '1');
    vm.activate(2);
    type(vm, '2');
    expect(vm.doc.join(), '\n# Plan\n\nA1\n\nB2\n');
    key(vm, LogicalKeyboardKey.keyZ, meta: true);
    key(vm, LogicalKeyboardKey.keyZ, meta: true);
    expect(vm.doc.join(), '\n# Plan\n\nA\n\nB\n');
    expect(vm.active, 1); // back where the first change was made
    key(vm, LogicalKeyboardKey.keyZ, meta: true, shift: true);
    expect(vm.doc.join(), '\n# Plan\n\nA1\n\nB\n');
    await vm.save();
    expect(file(ws), '$head# Plan\n\nA1\n\nB\n');
  });

  test('/ opens the command menu; typing filters it; Enter applies the command', () async {
    final (:vm, ws: _, nav: _) = await editing('Goals');
    vm.activate(1);
    vm.text.selection = const TextSelection.collapsed(offset: 0);
    type(vm, '/');
    expect(vm.menu, isA<SlashMenu>());
    type(vm, 'h2');
    expect(vm.slashItems.first.label, 'Heading 2');
    key(vm, LogicalKeyboardKey.enter);
    expect(vm.menu, isNull);
    expect(vm.text.text, '## Goals');
  });

  test('a divider from / goes in as its own block, with a new paragraph after it to type in', () async {
    final (:vm, :ws, nav: _) = await editing('Intro.');
    vm.openTail();
    type(vm, '/divider');
    key(vm, LogicalKeyboardKey.enter);
    type(vm, 'Next.');
    await vm.save();
    expect(file(ws), '$head# Plan\n\nIntro.\n\n---\n\nNext.\n');
  });

  test('[[ closes itself and opens the link menu; choosing an issue inserts its link', () async {
    final (:vm, ws: _, nav: _) = await editing('See ');
    vm.activate(1);
    type(vm, '[');
    type(vm, '[');
    expect(vm.text.text, 'See [[]]');
    expect(vm.menu, isA<LinkMenu>());
    type(vm, 'ORB-007');
    final pick = vm.linkItems.first;
    expect(pick.kind, 'Issue');
    expect(pick.link, '[[ORB-007]]');
    key(vm, LogicalKeyboardKey.enter);
    expect(vm.text.text, 'See ${pick.link}');
    expect(vm.menu, isNull);
  });

  test('Esc selects the block; ⇧↓ extends; ⌘C copies the Markdown; ⌫ deletes; ⌘V pastes after', () async {
    final (:vm, :ws, nav: _) = await editing('A\n\nB\n\nC');
    vm.activate(1);
    key(vm, LogicalKeyboardKey.escape);
    expect(vm.focus, EditorFocus.blocks);
    expect(vm.selected, (start: 1, end: 1));
    key(vm, LogicalKeyboardKey.arrowDown, shift: true);
    expect(vm.selected, (start: 1, end: 2));
    key(vm, LogicalKeyboardKey.keyC, meta: true);
    await Future<void>.delayed(Duration.zero);
    expect(clipboard, 'A\n\nB');
    key(vm, LogicalKeyboardKey.backspace);
    expect(vm.doc.join(), '\n# Plan\n\nC\n');
    expect(vm.selected, (start: 1, end: 1));
    key(vm, LogicalKeyboardKey.keyV, meta: true);
    await Future<void>.delayed(Duration.zero);
    expect(vm.doc.join(), '\n# Plan\n\nC\n\nA\n\nB\n');
    expect(vm.selected, (start: 2, end: 3));
    await vm.save();
    expect(file(ws), '$head# Plan\n\nC\n\nA\n\nB\n');
  });

  test('selected blocks move with ⌥⇧↑/↓ and duplicate with ⌘D; Esc gives the keyboard back', () async {
    final (:vm, ws: _, nav: _) = await editing('A\n\nB\n\nC');
    vm.selectBlock(1);
    key(vm, LogicalKeyboardKey.arrowDown, shift: true, alt: true);
    expect(vm.doc.join(), '\n# Plan\n\nB\n\nA\n\nC\n');
    expect(vm.selected, (start: 2, end: 2));
    key(vm, LogicalKeyboardKey.keyD, meta: true);
    expect(vm.doc.join(), '\n# Plan\n\nB\n\nA\n\nA\n\nC\n');
    vm.moveBlocks((start: 3, end: 3), 0); // dragged to the top
    expect(vm.doc.blocks.map((b) => b.text), ['A', '# Plan', 'B', 'A', 'C']);
    key(vm, LogicalKeyboardKey.escape);
    expect(vm.focus, EditorFocus.none);
  });

  test('a folded heading hides its section, and moves with it', () async {
    final (:vm, ws: _, nav: _) = await editing('## One\n\na\n\n## Two\n\nb');
    expect(vm.canFold(1), isTrue);
    vm.toggleFold(1);
    expect([for (final i in vm.visible) vm.doc.blocks[i].text], ['# Plan', '## One', '## Two', 'b']);
    vm.selectBlock(1);
    vm.moveSelected(1);
    // It moves past the next block on screen, with what is folded under it.
    expect(vm.doc.blocks.map((b) => b.text), ['# Plan', '## Two', '## One', 'a', 'b']);
  });

  test('a click on a task box ticks it in the file', () async {
    final (:vm, :ws, nav: _) = await editing('- [ ] first\n- [ ] second');
    vm.toggleTaskAt(1, 1);
    await vm.save();
    expect(file(ws), '$head# Plan\n\n- [ ] first\n- [x] second\n');
  });

  test('table cells: edit one, Tab on, past the last cell a row is added; only those rows change', () async {
    final (:vm, :ws, nav: _) = await editing('| A | B |\n|---|---|\n| 1 |  2 |');
    vm.editCell(1, 1, 1);
    expect(vm.cellText.text, '2');
    vm.cellText.text = 'two';
    vm.onCellKey(LogicalKeyboardKey.tab); // past the last cell: a new row
    expect(vm.cell, (block: 1, row: 2, col: 0));
    vm.cellText.text = '3';
    vm.onCellKey(LogicalKeyboardKey.escape);
    expect(vm.focus, EditorFocus.blocks);
    await vm.save();
    expect(file(ws), '$head# Plan\n\n| A | B |\n|---|---|\n| 1 | two |\n| 3 |  |\n');
  });

  test('column widths are a comment above the table; fitting to content takes it away; ⌘Z undoes each', () async {
    final (:vm, :ws, nav: _) = await editing('| A | B |\n|---|---|\n| 1 | 2 |');
    vm.sizeTableColumns(1, [30, 70]);
    await vm.save();
    expect(file(ws), '$head# Plan\n\n<!-- column widths: 30% 70% -->\n| A | B |\n|---|---|\n| 1 | 2 |\n');
    vm.sizeTableColumns(1, null);
    await vm.save();
    expect(file(ws), '$head# Plan\n\n| A | B |\n|---|---|\n| 1 | 2 |\n');
    vm.undo();
    await vm.save();
    expect(file(ws), contains('<!-- column widths: 30% 70% -->'));
  });

  test(
    'copy: one block as Markdown, or the whole document as on screen (unsaved text too), not its frontmatter',
    () async {
      final (:vm, ws: _, nav: _) = await editing('First paragraph.\n\n| A | B |\n|---|---|\n| 1 | 2 |');
      await vm.copyBlock(2);
      expect(clipboard, '| A | B |\n|---|---|\n| 1 | 2 |');
      expect(vm.repository.notice.value?.text, 'Copied the block');
      vm.activate(1);
      vm.text.text = 'First paragraph, edited.'; // not saved yet
      await vm.copyAll();
      expect(clipboard, '# Plan\n\nFirst paragraph, edited.\n\n| A | B |\n|---|---|\n| 1 | 2 |');
      expect(clipboard, isNot(contains('---\nstatus')));
      expect(vm.repository.notice.value?.text, 'Copied the whole document');
    },
  );

  test('a pasted image is saved in the workspace\'s Media folder and shown where the caret was', () async {
    final (:vm, :ws, nav: _) = await editing('Intro.');
    readClipboardText = () async => null;
    readClipboardImage = () async => Uint8List.fromList([137, 80, 78, 71]);
    vm.activate(1);
    await vm.paste();
    expect(File('$ws/Media/Pasted image.png').existsSync(), isTrue);
    expect(vm.repository.workspace!.otherPaths, contains('Media/Pasted image.png'));
    await vm.save();
    expect(file(ws), '$head# Plan\n\nIntro.\n\n![[Pasted image.png]]\n');
  });

  test('pasting a URL over selected text links it', () async {
    final (:vm, ws: _, nav: _) = await editing('Read the docs');
    clipboard = 'https://example.com';
    vm.activate(1);
    vm.text.selection = const TextSelection(baseOffset: 9, extentOffset: 13);
    await vm.paste();
    expect(vm.text.text, 'Read the [docs](https://example.com)');
  });

  test('a link to a document that does not exist makes it beside this one, and opens it', () async {
    final (:vm, ws: _, :nav) = await editing('See [[Roadmap]].');
    expect(vm.resolve('Roadmap'), isNull);
    await vm.createLinkedDocument('Roadmap');
    expect(vm.resolve('Roadmap'), 'Pods/ORB/Library/Roadmap.md');
    expect(nav.current, const DocTarget('Pods/ORB/Library/Roadmap.md'));
  });

  test('on a document\'s own page, ⌘Z is the document\'s alone: with nothing left to undo it stops there', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
    await repository.apply(const SetProperty('ORB-003', 'priority', 1)); // an edit elsewhere, earlier
    await repository.apply(const CreateDocument('Pods/ORB/Library', 'Fresh', body: 'x\n'));
    final own = DocumentEditorViewModel(
      repository: repository,
      nav: nav,
      path: 'Pods/ORB/Library/Fresh.md',
      ownsUndo: true,
    );
    addTearDown(own.dispose);
    expect(own.onIdleKey(LogicalKeyboardKey.keyZ, meta: true), KeyEventResult.handled);
    expect(own.onIdleKey(LogicalKeyboardKey.keyZ, meta: true, shift: true), KeyEventResult.handled);
    expect(repository.notice.value?.text, 'Nothing more to redo in this document');
    // A project's overview shares its page with the project's properties: their ⌘Z goes on to the workspace.
    final overview = DocumentEditorViewModel(
      repository: repository,
      nav: nav,
      path: repository.workspace!.project('P-ORB-001')!.readme.path,
    );
    addTearDown(overview.dispose);
    expect(overview.onIdleKey(LogicalKeyboardKey.keyZ, meta: true), KeyEventResult.ignored);
  });

  group('the title names the file (the file name is the name; its heading follows)', () {
    /// Replaces the title block's text with [title] and leaves it, as clicking into the body would.
    Future<void> retitle(DocumentEditorViewModel vm, String title) async {
      vm.activate(0);
      vm.text.value = TextEditingValue(
        text: '# $title',
        selection: TextSelection.collapsed(offset: title.length + 2),
      );
      vm.activate(1);
      await pumpEventQueue();
      await vm.idle;
      await vm.save(); // when nothing was renamed, what was typed is still waiting out the save delay
    }

    test('leaving an edited title renames the file; links to it follow; the heading keeps what was typed', () async {
      final (:vm, :ws, nav: _) = await editing('Steps.\n');
      final repository = vm.repository;
      await repository.apply(const WriteBody('Pods/ORB/Library/Vision.md', '# Vision\n\nSee [[Plan]].\n'));
      await retitle(vm, 'Launch plan: v2');
      expect(File('$ws/$path').existsSync(), isFalse);
      final moved = File('$ws/Pods/ORB/Library/Launch plan- v2.md').readAsStringSync(); // ':' is not a file name
      expect(moved, contains('# Launch plan: v2\n\nSteps.\n'));
      expect(File('$ws/Pods/ORB/Library/Vision.md').readAsStringSync(), contains('[[Launch plan- v2]]'));
      await repository.undo(); // one step: the name goes back (the heading stays as typed: that was its own save)
      expect(File('$ws/$path').existsSync(), isTrue);
    });

    test('typing in the title renames nothing until it is left; an unchanged title renames nothing', () async {
      final (:vm, :ws, nav: _) = await editing('Steps.\n');
      vm.activate(0);
      vm.text.value = const TextEditingValue(text: '# Planning', selection: TextSelection.collapsed(offset: 10));
      await vm.save();
      expect(File('$ws/$path').readAsStringSync(), contains('# Planning'));
      expect(File('$ws/$path').existsSync(), isTrue); // still Plan.md while the title is being typed
      vm.activate(0);
      vm.activate(1);
      await vm.idle;
      expect(File('$ws/Pods/ORB/Library/Planning.md').existsSync(), isTrue); // left: now it follows
    });

    test('a heading that already differed from the file name is the writer\'s own: the file keeps its name', () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      await repository.apply(const CreateDocument('Pods/ORB/Library', 'notes-2026', body: 'x\n'));
      const at = 'Pods/ORB/Library/notes-2026.md';
      await repository.apply(const WriteBody(at, '# Field notes\n\nx\n'));
      final vm = DocumentEditorViewModel(repository: repository, nav: nav, path: at);
      addTearDown(vm.dispose);
      await retitle(vm, 'Field notes, Nov');
      expect(File('$ws/$at').readAsStringSync(), contains('# Field notes, Nov'));
      expect(File('$ws/$at').existsSync(), isTrue);
    });

    test('a name already taken is refused and said; the file keeps its name', () async {
      final (:vm, :ws, nav: _) = await editing('Steps.\n');
      await retitle(vm, 'Vision');
      expect(File('$ws/$path').readAsStringSync(), contains('# Vision'));
      expect(vm.repository.notice.value?.text, contains('already'));
    });
  });

  test('clicking below a new document\'s empty block before typing keeps editing it (it used to throw)', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
    await repository.apply(const CreateDocument('Pods/ORB/Library', 'Blank'));
    final vm = DocumentEditorViewModel(repository: repository, nav: nav, path: 'Pods/ORB/Library/Blank.md');
    addTearDown(vm.dispose);
    expect(vm.active, 1); // a new document opens ready to type under its heading
    vm.openTail(); // the click below it
    vm.activate(1); // or on it
    expect(vm.active, 1);
    expect(vm.doc.blocks.map((b) => b.text), ['# Blank', '']);
    type(vm, 'Typed.');
    await vm.save();
    expect(File('${repository.root}/Pods/ORB/Library/Blank.md').readAsStringSync(), endsWith('# Blank\n\nTyped.\n'));
  });
}
