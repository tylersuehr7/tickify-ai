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

/// A team's Documents list, against real files: each row is named by its file (the name; its heading follows), and
/// its menu (right click, Control-click, ⋯) renames it, shows it in its folder, copies a link to it, or trashes it.
void main() {
  final temps = <String>[];
  final launcher0 = launcher, copyText0 = copyText;
  tearDown(() {
    launcher = launcher0;
    copyText = copyText0;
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
    final ws = copyFixture(fixedName: 'tks_golden_documents_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.apply(const CreateDocument('Orbit/Resources', 'launch-notes', body: 'Steps.\n'));
      // Its heading says something else: the list shows the file's name.
      await c.apply(const WriteBody('Orbit/Resources/launch-notes.md', '# Launch notes, draft\n\nSteps.\n'));
      await c.problemsReady;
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
    nav.go(const TeamDocumentsTarget('ORB'));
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
  const notes = 'Orbit/Resources/launch-notes.md';

  testWidgets('rows are named by their files; the menu renames, copies a link, shows its folder, and trashes', (
    tester,
  ) async {
    final (:c, nav: _, :ws) = await boot(tester);
    expect(find.descendant(of: key('doc-$notes'), matching: find.text('launch-notes')), findsOneWidget);
    expect(find.text('Launch notes, draft'), findsNothing);

    // Right click: the menu.
    await tester.tap(key('doc-$notes'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('documents-menu'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/documents_menu_dark.png'));

    // Copy link: an Obsidian link by name.
    String? copied;
    copyText = (t) async => copied = t;
    await tester.tap(key('document-copy-link'));
    await tester.pumpAndSettle();
    expect(copied, '[[launch-notes]]');

    // Show in its folder: the file, selected in its folder.
    final opened = <List<String>>[];
    launcher = (args) async => opened.add(args);
    await tester.tap(key('doc-$notes'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('document-reveal'));
    await tester.pumpAndSettle();
    expect(opened.single, ['-R', '${c.root}/$notes']);

    // Control-click is a right click too; Rename opens the name in place; Enter renames the file.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(key('doc-$notes'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.tap(key('document-rename'));
    await tester.pumpAndSettle();
    expect(key('document-rename-$notes'), findsOneWidget);
    await tester.enterText(find.descendant(of: key('documents-list'), matching: find.byType(EditableText)), 'Launch');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    const launch = 'Orbit/Resources/Launch.md';
    await until(tester, () => key('doc-$launch').evaluate().isNotEmpty);
    expect(File('$ws/$notes').existsSync(), isFalse);
    expect(find.descendant(of: key('doc-$launch'), matching: find.text('Launch')), findsOneWidget);

    // A name already taken is refused in place.
    await tester.tap(key('doc-$launch'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('document-rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: key('documents-list'), matching: find.byType(EditableText)), 'Vision');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => key('documents-error').evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Move to trash, from ⋯; ⌘Z puts it back.
    await tester.tap(key('doc-$launch'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('document-delete'));
    await until(tester, () => key('doc-$launch').evaluate().isEmpty);
    expect(File('$ws/$launch').existsSync(), isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('doc-$launch').evaluate().isNotEmpty);
    expect(File('$ws/$launch').existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });

  testWidgets('a read-only workspace\'s menu only shows and copies', (tester) async {
    final (:c, nav: _, ws: _) = await boot(tester);
    c.close();
    // Reopened read-only: a newer format is read but never written.
    final ws = copyFixture(fixedName: 'tks_golden_documents_ro');
    temps.add(ws);
    final readme = File('$ws/README.md');
    readme.writeAsStringSync(readme.readAsStringSync().replaceFirst(RegExp(r'format: \d+'), 'format: 99'));
    await tester.runAsync(() => c.open(ws));
    await tester.pumpAndSettle();
    await tester.tap(key('doc-Orbit/Resources/Vision.md'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('document-reveal'), findsOneWidget);
    expect(key('document-copy-link'), findsOneWidget);
    expect(key('document-rename'), findsNothing);
    expect(key('document-delete'), findsNothing);
  });
}
