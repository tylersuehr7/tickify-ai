import 'dart:io';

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

/// The Library page: the workspace's own documents in folders (FORMAT.md F-37), against real files.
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
    await tester.tap(find.text('Library'));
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

    // A document in it, from its +: it opens to write in.
    await tester.tap(key('library-add-_Library/Notes'));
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
}
