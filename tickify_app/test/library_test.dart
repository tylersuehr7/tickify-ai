import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The Library pages: the workspace's own documents in folders, and each team's (format/v1.md F-37), against real files;
/// each document with its status (a button), version and dates (F-39, F-40).
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  var tests = 0;
  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_library_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
      await c.searchSynced;
    });
    final nav = Nav();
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

  /// Types [name] into the open name field and presses Enter.
  Future<void> name(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(ListView), matching: find.byType(EditableText)), name);
    await tester.testTextInput.receiveAction(TextInputAction.done);
  }

  testWidgets('the Library row opens it; folders and documents are made, renamed and trashed (⌘Z puts back)', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(find.text('Library').first); // the workspace's; each team has its own below
    await tester.pumpAndSettle();
    expect(nav.current, const LibraryTarget());
    expect(key('library-empty'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_empty_dark.png'));

    // A folder, at the top.
    await tester.tap(key('library-new-folder'));
    await name(tester, 'Notes');
    await until(
      tester,
      () => Directory('$ws/_Library/Notes').existsSync() && key('library-_Library/Notes').evaluate().isNotEmpty,
    );

    // A document in it, from its ⋯ (no + of its own: the menu has it): it opens to write in.
    await tester.tap(key('library-more-_Library/Notes'));
    await tester.pumpAndSettle();
    await tester.tap(key('library-new-document-in'));
    await name(tester, 'Plan');
    await until(tester, () => nav.current == const DocTarget('_Library/Notes/Plan.md'));
    expect(find.text('Plan'), findsWidgets); // its title, in the editor

    // Back in the Library: a document at the top too.
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('library-new-document'));
    await name(tester, 'Index');
    await until(tester, () => nav.current == const DocTarget('_Library/Index.md'));
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(key('library-_Library/Notes/Plan.md'), findsOneWidget); // Notes stayed open
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_dark.png'));

    // Rename the document from its ⋯.
    await tester.tap(key('library-more-_Library/Notes/Plan.md'));
    await tester.pumpAndSettle();
    expect(key('library-menu'), findsOneWidget);
    await tester.tap(key('library-rename'));
    await name(tester, 'Roadmap');
    await until(tester, () => key('library-_Library/Notes/Roadmap.md').evaluate().isNotEmpty);
    expect(File('$ws/_Library/Notes/Roadmap.md').readAsStringSync(), contains('# Roadmap'));

    // A taken name is refused, saying why; Esc leaves the field.
    await tester.tap(key('library-new-document'));
    await name(tester, 'index');
    await until(tester, () => key('library-error').evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('library-error'), findsNothing);

    // Trash the folder; ⌘Z brings it back with what was in it.
    await tester.tap(key('library-more-_Library/Notes'));
    await tester.pumpAndSettle();
    await tester.tap(key('library-delete'));
    await until(tester, () => key('library-_Library/Notes').evaluate().isEmpty);
    expect(Directory('$ws/_Library/Notes').existsSync(), isFalse);
    expect(c.notice.value?.text, 'Moved Notes to the trash');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('library-_Library/Notes').evaluate().isNotEmpty);
    expect(File('$ws/_Library/Notes/Roadmap.md').existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });

  testWidgets('G then L goes to the Library; a Library document lights its row', (tester) async {
    final (:c, :nav, ws: _) = await boot(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(nav.current, const LibraryTarget());
    await tester.runAsync(() => c.apply(const CreateDocument('_Library', 'Ideas')));
    nav.go(const DocTarget('_Library/Ideas.md'));
    await tester.pumpAndSettle();
    expect(find.text('Ideas'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('drag a document into a folder, a folder into another, back to the top; never into itself; ⌘Z', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.runAsync(() async {
      await c.apply(const CreateFolder(libraryFolder, 'Notes'));
      await c.apply(const CreateFolder(libraryFolder, 'Archive'));
      await c.apply(const CreateDocument(libraryFolder, 'Plan'));
    });
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();

    /// Drags [what] with the mouse to [to] (a row, or an offset), holding there for [hold].
    Future<void> drag(String what, Object to, {Duration hold = Duration.zero}) async {
      final g = await tester.startGesture(tester.getCenter(key('library-$what')), kind: PointerDeviceKind.mouse);
      await g.moveBy(const Offset(0, 12)); // past the slop: a drag, not a click
      await tester.pump();
      final at = to is Offset ? to : tester.getCenter(key('library-$to'));
      await g.moveTo(at);
      await tester.pump(hold);
      await tester.pump();
      await g.moveTo(at + const Offset(1, 0));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    // A document onto a folder: it goes in, and the folder opens to show it.
    await drag('_Library/Plan.md', '_Library/Notes');
    await until(tester, () => key('library-_Library/Notes/Plan.md').evaluate().isNotEmpty);
    expect(File('$ws/_Library/Notes/Plan.md').existsSync(), isTrue);
    expect(c.notice.value?.text, 'Moved Plan to Notes');

    // A folder onto itself, or onto what is inside it: nothing happens.
    await drag('_Library/Notes', '_Library/Notes/Plan.md');
    expect(Directory('$ws/_Library/Notes').existsSync(), isTrue);

    // A folder onto another (held there, the closed folder opens), with what is in it.
    await drag('_Library/Notes', '_Library/Archive', hold: const Duration(milliseconds: 800));
    await until(tester, () => key('library-_Library/Archive/Notes').evaluate().isNotEmpty);
    expect(File('$ws/_Library/Archive/Notes/Plan.md').existsSync(), isTrue);
    expect(key('library-_Library/Archive/Notes/Plan.md'), findsOneWidget); // still open, at its new place

    // A document onto empty space: back to the top of the Library.
    final below = tester.getBottomLeft(key('library-tree')) + const Offset(200, -40);
    await drag('_Library/Archive/Notes/Plan.md', below);
    await until(tester, () => key('library-_Library/Plan.md').evaluate().isNotEmpty);

    // ⌘Z takes the last move back.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('library-_Library/Archive/Notes/Plan.md').evaluate().isNotEmpty);

    // A click still opens and closes a folder, and opens a document.
    await tester.tap(key('library-_Library/Archive'));
    await tester.pumpAndSettle();
    expect(key('library-_Library/Archive/Notes'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'right click (or Control-click) a row: new document or folder there, rename, trash; empty space: at the top',
    (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      await tester.runAsync(() async {
        await c.apply(const CreateFolder(libraryFolder, 'Notes'));
        await c.apply(const CreateDocument('_Library/Notes', 'Plan'));
      });
      nav.memory.openLibraryFolders.add('_Library/Notes');
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();
      List<String?> menu() => [
        for (final t in tester.widgetList<Text>(find.descendant(of: key('library-menu'), matching: find.byType(Text))))
          t.data,
      ];

      // A document's menu: new things go beside it, in its folder.
      await tester.tap(key('library-_Library/Notes/Plan.md'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(menu(), [
        'New document',
        'New folder',
        'Set status…',
        'Draft',
        'Rename',
        'Show in its folder',
        'Copy link',
        '[[Plan]]',
        'Move to trash',
        '⌘Z undoes',
      ]);
      await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_menu_dark.png'));
      await tester.tap(key('library-new-document-in'));
      await name(tester, 'Beside');
      await until(tester, () => nav.current == const DocTarget('_Library/Notes/Beside.md'));
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();

      // Control-click is a right click.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(key('library-_Library/Notes'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(key('library-menu'), findsOneWidget);
      expect(key('library-_Library/Notes/Plan.md'), findsOneWidget); // the folder did not close
      await tester.tap(key('library-new-folder-in'));
      await name(tester, 'Inner');
      await until(tester, () => key('library-_Library/Notes/Inner').evaluate().isNotEmpty);

      // Empty space: new things go at the top of the Library.
      await tester.tapAt(tester.getBottomLeft(key('library-tree')) + const Offset(300, -40), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(menu(), ['New document', 'New folder']);
      await tester.tap(key('library-new-folder-in'));
      await name(tester, 'Top');
      await until(tester, () => key('library-_Library/Top').evaluate().isNotEmpty);
      expect(Directory('$ws/_Library/Top').existsSync(), isTrue);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('a document\'s status is a button in its column; final ones get a new version; the old one is struck', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    const plan = '_Library/Plan.md', old = '_Library/Plan 1.0.md';
    await tester.runAsync(() => c.apply(const CreateDocument(libraryFolder, 'Plan')));
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('library-status-$plan'), matching: find.text('Draft')), findsOneWidget);
    expect(find.descendant(of: key('library-version-$plan'), matching: find.text('1.0')), findsOneWidget);
    expect(find.descendant(of: key('library-created-$plan'), matching: find.text('Nov 12')), findsOneWidget);

    // The button picks the status: the workspace's (it has no team), the final ones marked.
    await tester.tap(key('library-status-$plan'));
    await tester.pumpAndSettle();
    expect(key('picker'), findsOneWidget);
    expect(find.descendant(of: key('picker'), matching: find.text('Final: read-only')), findsNWidgets(2));
    await tester.tap(find.descendant(of: key('picker'), matching: find.text('Approved')));
    await until(tester, () => c.workspace!.notes[plan]?.string('status') == 'Approved');
    expect(find.descendant(of: key('library-status-$plan'), matching: find.text('Approved')), findsOneWidget);

    // Final, so its menu makes a new version: the plain name is the new one; the one before is struck through.
    await tester.tap(key('library-$plan'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('library-new-version'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: key('picker'), matching: find.text('Major revision')));
    await until(tester, () => c.workspace!.notes.containsKey(old));
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('library-version-$plan'), matching: find.text('2.0')), findsOneWidget);
    expect(find.descendant(of: key('library-status-$plan'), matching: find.text('Draft')), findsOneWidget);
    expect(key('superseded-$old'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_versions_dark.png'));
    // A superseded version's status stays as it was decided: its button picks nothing (a click opens it, as the
    // rest of its row does).
    await tester.tap(key('library-status-$old'));
    await tester.pumpAndSettle();
    expect(key('picker'), findsNothing);
    expect(nav.current, const DocTarget(old));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a team\'s Library: its own documents; what is still in its Resources moves in with one click, ⌘Z back', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.runAsync(() async {
      for (final (path, text) in [
        ('Orbit/Resources/Brief.md', '# Brief\n'),
        ('Orbit/Resources/Specs/Engine.md', '# Engine\n'),
      ]) {
        File('$ws/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      await c.reload();
    });
    nav.go(const LibraryTarget('ORB'));
    await tester.pumpAndSettle();
    expect(find.text('Orbit · 1 document'), findsOneWidget);
    expect(key('library-Orbit/_Library/Vision.md'), findsOneWidget);
    expect(key('library-_Library/Vision.md'), findsNothing);
    expect(key('library-resources'), findsOneWidget);
    expect(find.text('2 documents are still in Resources'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/team_library_resources_dark.png'));

    await tester.tap(key('library-resources-move'));
    await until(tester, () => key('library-resources').evaluate().isEmpty);
    expect(File('$ws/Orbit/_Library/Specs/Engine.md').existsSync(), isTrue);
    expect(File('$ws/Orbit/Resources/Brief.md').existsSync(), isFalse);
    expect(key('library-Orbit/_Library/Brief.md'), findsOneWidget);
    expect(c.notice.value?.text, "Moved ORB's Resources into its Library");

    // ⌘Z: back where they were, and offered again.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => c.workspace!.notes.containsKey('Orbit/Resources/Brief.md'));
    expect(key('library-resources'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
