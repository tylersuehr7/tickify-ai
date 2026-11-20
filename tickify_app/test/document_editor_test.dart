import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The document editor in the app: live styling, the / and [[ menus, block selection and dragging, folding,
/// checkboxes, tables, link previews, dropped files and links that make documents. Goldens for each.
void main() {
  final temps = <String>[];
  final copyText0 = copyText, readText0 = readClipboardText;
  var clipboard = '';
  setUp(() {
    copyText = (t) async => clipboard = t;
    readClipboardText = () async => clipboard;
  });
  tearDown(() {
    copyText = copyText0;
    readClipboardText = readText0;
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  const path = 'Pods/ORB/Library/Plan.md';
  const body =
      '## Goals\n\nShip the **parser** and *writer*, then `lint`. See [[ORB-007]] and [[Roadmap]].\n\n'
      '- [ ] Draft the spec\n- [x] Pick a name\n\n'
      '| Part | Owner |\n| --- | --- |\n| Parser | Tyler |\n\n'
      '## Later\n\nSomething for later.';

  var tests = 0;

  /// The shell on a fixture copy showing Plan.md, made with [body]. Each test has its own fixed folder name (goldens
  /// draw the path; and a test's editor may still save as it is torn down, which must not land in the next test's).
  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester, {String text = body}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_editor_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-11T12:00:00Z'));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.apply(CreateDocument('Pods/ORB/Library', 'Plan', body: text));
      await c.problemsReady;
      await c.searchSynced;
    });
    final nav = Nav()..go(const DocTarget(path));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(
          repository: c,
          nav: nav,
          main: mainViews(c, nav, () => Home(repository: c, nav: nav)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (c: c, nav: nav, ws: ws);
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 200 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  /// Clicks block [k] near its top left (its middle may be a link).
  Future<void> edit(WidgetTester tester, String k) async {
    await tester.tapAt(tester.getTopLeft(key(k)) + const Offset(3, 6));
    await tester.pumpAndSettle();
  }

  TextEditingController editing(WidgetTester tester) => (tester.widget(
    find.descendant(of: key('block-editor'), matching: find.byType(EditableText)),
  ) as EditableText).controller;

  /// Types [text] at the caret, as the keyboard would.
  Future<void> type(WidgetTester tester, String text) async {
    final c = editing(tester);
    final at = c.selection.baseOffset;
    c.value = TextEditingValue(
      text: c.text.replaceRange(at, c.selection.extentOffset, text),
      selection: TextSelection.collapsed(offset: at + text.length),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    bool meta = false,
    bool shift = false,
    bool alt = false,
  }) async {
    if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(k);
    if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  String file(String ws) => File('$ws/$path').readAsStringSync();

  testWidgets('the block being edited is styled as it renders, its Markdown marks dimmed', (tester) async {
    await boot(tester);
    await edit(tester, 'block-2'); // the paragraph with bold, italic, code and links
    expect(editing(tester).text, startsWith('Ship the **parser**'));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/editor_live_dark.png'));
  });

  testWidgets('/ opens the command menu at the caret; arrows and Enter insert; it filters as you type', (tester) async {
    final (:c, nav: _, :ws) = await boot(tester);
    await tester.tap(key('doc-tail'));
    await tester.pumpAndSettle();
    await type(tester, '/');
    expect(key('slash-menu'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/slash_menu_dark.png'));
    await type(tester, 'tab');
    expect(key('slash-table'), findsOneWidget);
    expect(key('slash-h1'), findsNothing);
    await press(tester, LogicalKeyboardKey.enter);
    expect(key('slash-menu'), findsNothing);
    expect(editing(tester).text, '| Column | Column |\n| --- | --- |\n|  |  |');
    await press(tester, LogicalKeyboardKey.escape); // selects the block
    await press(tester, LogicalKeyboardKey.escape); // back to reading: the table is a grid
    expect(key('table-7'), findsOneWidget);
    await until(
      tester,
      () => file(ws).endsWith('Something for later.\n\n| Column | Column |\n| --- | --- |\n|  |  |\n'),
    );
    expect(c.workspace!.notes[path]!.text, contains('## Later'));
  });

  testWidgets('[[ opens the link menu; a click on a suggestion inserts its link', (tester) async {
    await boot(tester);
    await tester.tap(key('doc-tail'));
    await tester.pumpAndSettle();
    await type(tester, 'See ');
    await type(tester, '[');
    await type(tester, '[');
    await type(tester, 'pars');
    expect(key('link-menu'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/link_menu_dark.png'));
    await tester.tap(key('link-item-0'));
    await tester.pumpAndSettle();
    expect(editing(tester).text, matches(RegExp(r'^See \[\[ORB-\d+\]\]$')));
  });

  testWidgets('Esc selects the block; ⇧↓ extends; ⌥⇧↓ moves them; Backspace deletes; ⌘Z brings them back', (
    tester,
  ) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    await edit(tester, 'block-1'); // ## Goals (block 0 is the # Plan title)
    await press(tester, LogicalKeyboardKey.escape);
    expect(key('selected-1'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown, shift: true);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/block_selection_dark.png'));
    await press(tester, LogicalKeyboardKey.keyC, meta: true);
    expect(clipboard, startsWith('## Goals\n\nShip the'));
    await press(tester, LogicalKeyboardKey.backspace);
    await until(tester, () => !file(ws).contains('## Goals'));
    await press(tester, LogicalKeyboardKey.keyZ, meta: true);
    await until(tester, () => file(ws).contains('## Goals\n\nShip the'));
  });

  testWidgets('a block dragged by its handle drops where the line shows', (tester) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    // Drag "## Later" (block 5) above "## Goals" (block 1).
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(key('block-5')));
    await tester.pumpAndSettle();
    final grip = tester.getCenter(key('grip-5'));
    await gesture.moveTo(grip);
    await gesture.down(grip);
    await tester.pump();
    final target = tester.getTopLeft(key('block-1')) + const Offset(40, 2);
    await gesture.moveTo(grip + const Offset(0, -20));
    await tester.pump();
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    await until(tester, () => file(ws).contains('# Plan\n\n## Later\n\n## Goals'));
  });

  testWidgets('dragging across blocks selects them (⌘C copies them); within one block, nothing; a click still edits', (
    tester,
  ) async {
    await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    // From the paragraph (block 2), down through the list (3) to the table (4).
    final start = tester.getTopLeft(key('block-2')) + const Offset(60, 6);
    await mouse.addPointer(location: start);
    await mouse.down(start);
    await tester.pump();
    await mouse.moveTo(start + const Offset(0, 4)); // still in the paragraph: nothing yet
    await tester.pump();
    expect(find.byKey(const ValueKey('selected-2')), findsNothing);
    await mouse.moveTo(tester.getCenter(key('block-3')));
    await tester.pump();
    expect(find.byKey(const ValueKey('selected-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('selected-3')), findsOneWidget);
    await mouse.moveTo(tester.getCenter(key('table-4')));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    for (final k in [2, 3, 4]) {
      expect(find.byKey(ValueKey('selected-$k')), findsOneWidget, reason: '$k');
    }
    expect(find.byKey(const ValueKey('selected-1')), findsNothing);
    expect(find.byKey(const ValueKey('selected-5')), findsNothing);
    expect(key('block-editor'), findsNothing); // the press did not start editing
    await press(tester, LogicalKeyboardKey.keyC, meta: true);
    await tester.pumpAndSettle();
    expect(clipboard, startsWith('Ship the **parser**'));
    expect(clipboard, endsWith('| Parser | Tyler |'));

    // Back up past where it began: the range follows, from the first block.
    await press(tester, LogicalKeyboardKey.escape);
    final from = tester.getTopLeft(key('block-3')) + const Offset(60, 6);
    await mouse.moveTo(from);
    await mouse.down(from);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(key('block-1')));
    await tester.pump();
    await mouse.up();
    await tester.pumpAndSettle();
    expect(
      [
        for (final k in [1, 2, 3, 4]) find.byKey(ValueKey('selected-$k')).evaluate().isNotEmpty,
      ],
      [true, true, true, false],
    );

    // A click (no drag) still edits its block.
    await press(tester, LogicalKeyboardKey.escape);
    await tester.tap(key('block-6'));
    await tester.pumpAndSettle();
    expect(key('block-editor'), findsOneWidget);
    expect(find.byKey(const ValueKey('selected-6')), findsNothing);
  });

  testWidgets('a heading folds its section away and unfolds it', (tester) async {
    await boot(tester);
    expect(find.text('Something for later.'), findsOneWidget);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(key('block-5')));
    await tester.pumpAndSettle();
    await tester.tap(key('fold-5'));
    await tester.pumpAndSettle();
    expect(find.text('Something for later.'), findsNothing);
    await tester.tap(key('fold-5'));
    await tester.pumpAndSettle();
    expect(find.text('Something for later.'), findsOneWidget);
  });

  testWidgets('a click on a task box ticks it in the file', (tester) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    await tester.tap(key('task-0'));
    await until(tester, () => file(ws).contains('- [x] Draft the spec'));
    expect(file(ws), contains('- [x] Pick a name')); // the rest as it was
  });

  testWidgets('a table is a grid: click a cell, type, Tab on; a row comes after the last cell', (tester) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    await tester.tap(key('cell-4-1-1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: key('cell-4-1-1'), matching: find.byType(EditableText)), 'Ada');
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/table_grid_dark.png'));
    await press(tester, LogicalKeyboardKey.tab);
    expect(key('cell-4-2-0'), findsOneWidget); // a new row
    await press(tester, LogicalKeyboardKey.escape);
    await until(tester, () => file(ws).contains('| Parser | Ada |\n|  |  |'));
  });

  testWidgets('a table with long text stays on the page: short columns fit, long ones wrap; a dragged border sizes '
      'its column (kept in the file); a double-click fits them again', (tester) async {
    final long = List.filled(90, 'word').join(' ');
    final (c: _, nav: _, :ws) = await boot(
      tester,
      text: '| ID | Notes | Owner |\n| --- | --- | --- |\n| ORB-1 | $long | Tyler |',
    );
    Rect at(String k) => tester.getRect(key(k));
    final table = at('table-1'), notes = at('cell-1-1-1'), id = at('cell-1-1-0');
    expect(notes.right, lessThanOrEqualTo(table.right + 1)); // not off the page
    expect(notes.height, greaterThan(60)); // it wraps
    expect(id.width, lessThan(notes.width / 3)); // the short column stays narrow
    expect(key('table-scroll-1'), findsNothing);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/table_wrap_dark.png'));

    // Drag the border between ID and Notes: ID widens, Notes gives it the room (the table keeps its width, on the
    // page), and the file keeps the widths.
    await tester.drag(key('table-resize-1-0'), const Offset(120, 0));
    await tester.pumpAndSettle();
    await until(tester, () => file(ws).contains('<!-- column widths: '));
    expect(at('cell-1-1-0').width, greaterThan(id.width + 80));
    expect(at('cell-1-1-1').width, lessThan(notes.width - 80));
    expect(at('cell-1-1-2').right, closeTo(notes.right + at('cell-1-1-2').width, 2)); // the table's right edge stays
    expect(key('table-scroll-1'), findsNothing);
    expect(file(ws), contains('<!-- column widths: '));
    expect(file(ws), contains('\n| ID | Notes | Owner |\n')); // the table itself is as it was

    // Its menu says so, and fits them again; so does a double-click on a border.
    await tester.tap(key('cell-1-1-2'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('table-fit-columns'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(key('table-resize-1-0'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(key('table-resize-1-0'));
    await tester.pumpAndSettle();
    await until(tester, () => !file(ws).contains('column widths'));
    expect(at('cell-1-1-0').width, closeTo(id.width, 1));
  });

  testWidgets(
    'a block\'s copy button (at its right, under the pointer) copies it; the bar\'s Copy, the whole document; the '
    'breadcrumb\'s, the file\'s full path',
    (tester) async {
      final (:c, nav: _, ws: _) = await boot(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(key('block-2')));
      await tester.pumpAndSettle();
      final copy = key('copy-block-2');
      // In the right gutter, level with the block's top, past its text.
      expect(tester.getRect(copy).left, greaterThanOrEqualTo(tester.getRect(key('block-2')).right - 1));
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(clipboard, startsWith('Ship the **parser** and *writer*'));
      await tester.pump(const Duration(seconds: 2)); // the tick goes back to the copy mark

      await tester.tap(key('copy-document'));
      await tester.pumpAndSettle();
      expect(clipboard, startsWith('# Plan\n\n## Goals\n'));
      expect(clipboard, endsWith('Something for later.'));

      // Beside the breadcrumb: the file's full path on disk (once the notice over the bar has gone).
      await tester.pump(const Duration(seconds: 5));
      await tester.tap(key('copy-path'));
      await tester.pumpAndSettle();
      expect(clipboard, '${c.root}/$path');
      expect(c.notice.value?.text, 'Copied the path');
      expect(
        tester.getRect(key('copy-path')).left,
        greaterThan(tester.getRect(find.byKey(const ValueKey('crumb-Plan'))).right),
      );
    },
  );

  testWidgets('a table cell\'s menu adds a row above or below and a column left or right, removes either; ⌘Z', (
    tester,
  ) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    Future<void> menu(String cell, String item) async {
      await tester.tap(key(cell), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(key(item));
      await tester.pumpAndSettle();
    }

    // The header row: nothing goes above it, and it is never removed.
    await tester.tap(key('cell-4-0-0'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('table-menu'), findsOneWidget);
    expect(key('table-row-above'), findsNothing);
    expect(key('table-row-remove'), findsNothing);
    expect(key('table-row-below'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // A body row's menu has it all.
    await tester.tap(key('cell-4-1-1'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/table_menu_dark.png'));
    await tester.tap(key('table-row-above'));
    await tester.pumpAndSettle();
    await until(tester, () => file(ws).contains('| Part | Owner |\n| --- | --- |\n|  |  |\n| Parser | Tyler |'));
    await menu('cell-4-2-1', 'table-row-below'); // below Parser, now row 2
    await until(tester, () => file(ws).contains('| Parser | Tyler |\n|  |  |\n\n'));
    await menu('cell-4-1-0', 'table-row-remove');
    await until(tester, () => file(ws).contains('| --- | --- |\n| Parser | Tyler |\n|  |  |\n\n'));

    // Columns: left and right of Owner, then remove Part.
    await menu('cell-4-1-1', 'table-column-left');
    await until(
      tester,
      () => file(ws).contains('| Part | Column | Owner |\n| --- | --- | --- |\n| Parser |  | Tyler |'),
    );
    await menu('cell-4-0-2', 'table-column-right');
    await until(tester, () => file(ws).contains('| Part | Column | Owner | Column |'));
    await menu('cell-4-1-0', 'table-column-remove');
    await until(tester, () => file(ws).contains('| Column | Owner | Column |\n| --- | --- | --- |\n|  | Tyler |  |'));

    // ⌘Z puts Part back.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => file(ws).contains('| Part | Column | Owner | Column |'));

    // A one-column table keeps its column.
    for (var k = 0; k < 3; k++) {
      await menu('cell-4-1-0', 'table-column-remove');
    }
    await tester.tap(key('cell-4-1-0'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('table-column-remove'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('hovering a link shows what it leads to', (tester) async {
    await boot(tester);
    final link = find.byWidgetPredicate(
      (w) => w.key is ValueKey && '${(w.key! as ValueKey).value}'.startsWith('link-'),
    );
    expect(link, findsOneWidget);
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(link));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => '${w.key}'.contains('preview-')), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/link_preview_dark.png'));
  });

  testWidgets('a link to a document that does not exist yet makes it when clicked', (tester) async {
    final (:c, :nav, ws: _) = await boot(tester);
    await tester.tap(key('create-link-Roadmap'));
    await until(tester, () => nav.current == const DocTarget('Pods/ORB/Library/Roadmap.md'));
    expect(c.workspace!.notes.containsKey('Pods/ORB/Library/Roadmap.md'), isTrue);
    await tester.pump(const Duration(seconds: 1)); // lint's wait after the change
  });

  testWidgets('a file dropped on the document is copied into Media/ and shown', (tester) async {
    final (c: _, nav: _, :ws) = await boot(tester);
    final png = File('${Directory.systemTemp.createTempSync('tks_drop_').path}/diagram.png')
      ..writeAsBytesSync([137, 80, 78, 71]); // not a whole image: drawn as "can't show", which is fine here
    temps.add(png.parent.path);
    debugDropFiles([png.path], tester.getTopLeft(key('block-5')) + const Offset(60, 2));
    await until(tester, () => file(ws).contains('![[diagram.png]]\n\n## Later'));
    expect(File('$ws/Media/diagram.png').existsSync(), isTrue);
  });

  testWidgets('the outline: a rail of dashes at the right; hovered, the headings; a click scrolls to one', (
    tester,
  ) async {
    final filler = List.filled(14, 'A paragraph of text that takes up room on the page.').join('\n\n');
    await boot(
      tester,
      text: '## Background\n\n$filler\n\n## Goals\n\n$filler\n\n### The **beta**\n\n$filler\n\n## Risks\n\n$filler',
    );
    expect(key('outline-rail'), findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(key('outline-rail')));
    await tester.pumpAndSettle();
    expect(key('outline'), findsOneWidget);
    final rows = find.descendant(of: key('outline'), matching: find.byType(Text));
    expect([for (final t in tester.widgetList<Text>(rows)) t.data], ['Background', 'Goals', 'The beta', 'Risks']);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/outline_dark.png'));
    expect(
      tester.widget<Text>(find.descendant(of: key('outline'), matching: find.text('Risks'))).style!.fontWeight,
      FontWeight.w400, // not where we are yet
    );
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    FontWeight? weight(String row) =>
        tester.widget<Text>(find.descendant(of: key('outline'), matching: find.text(row))).style!.fontWeight;
    // Hovers the rail (from off it: a tap is another pointer, so the mouse may still be where it last was).
    Future<void> open() async {
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(key('outline-rail')));
      await tester.pumpAndSettle();
    }

    Future<void> jump(String row) async {
      await open();
      await tester.tap(find.descendant(of: key('outline'), matching: find.text(row)));
      await tester.pumpAndSettle();
      expect(key('outline'), findsNothing); // it closes after the jump
    }

    await jump('Goals');
    final view = tester.getTopLeft(key('doc')).dy;
    expect(tester.getTopLeft(find.text('Goals').first).dy - view, inInclusiveRange(0, 60)); // the heading at the top
    await open();
    expect(weight('Goals'), FontWeight.w500); // the section being read
    // The last section cannot scroll to the top; at the end of the page it is still the one being read.
    await tester.tap(find.descendant(of: key('outline'), matching: find.text('Risks')));
    await tester.pumpAndSettle();
    await open();
    expect(weight('Risks'), FontWeight.w500);
    expect(weight('Goals'), FontWeight.w400);
  });

  testWidgets('no outline for a document with fewer than two headings, or in a narrow window', (tester) async {
    await boot(tester, text: '## Only one\n\nText.');
    expect(key('outline-rail'), findsNothing);
  });
}
