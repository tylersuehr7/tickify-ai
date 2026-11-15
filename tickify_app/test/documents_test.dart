import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/documents/document_rules.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// A project's Documents list, against real files: each row is named by its file (the name; its heading follows), and
/// its menu (right click, Control-click, ⋯) renames it, shows it in its folder, copies a link to it, or trashes it.
/// Documents have a status (F-39): before the name, a filter, set from the menu, the page or Settings' final ones.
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
  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(
    WidgetTester tester, {
    Size size = const Size(1600, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_documents_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.apply(
        const CreateDocument('Orbit/Projects/P-ORB-001 Engine/Resources', 'launch-notes', body: 'Steps.\n'),
      );
      // Its heading says something else: the list shows the file's name.
      await c.apply(
        const WriteBody(
          'Orbit/Projects/P-ORB-001 Engine/Resources/launch-notes.md',
          '# Launch notes, draft\n\nSteps.\n',
        ),
      );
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
    nav.openProject('P-ORB-001', tab: ProjectTab.documents);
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
  const notes = 'Orbit/Projects/P-ORB-001 Engine/Resources/launch-notes.md';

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
    const launch = 'Orbit/Projects/P-ORB-001 Engine/Resources/Launch.md';
    await until(tester, () => key('doc-$launch').evaluate().isNotEmpty);
    expect(File('$ws/$notes').existsSync(), isFalse);
    expect(find.descendant(of: key('doc-$launch'), matching: find.text('Launch')), findsOneWidget);

    // A name already taken is refused in place.
    await tester.tap(key('doc-$launch'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('document-rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: key('documents-list'), matching: find.byType(EditableText)), 'Design');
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
    await tester.tap(key('doc-Orbit/Projects/P-ORB-001 Engine/Resources/Design.md'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(key('document-reveal'), findsOneWidget);
    expect(key('document-copy-link'), findsOneWidget);
    expect(key('document-rename'), findsNothing);
    expect(key('document-delete'), findsNothing);
  });

  Future<void> undo(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  }

  /// The status a row shows in its Status column: the one whose icon it draws.
  String? shown(WidgetTester tester, String path) {
    final icon = tester.widget<StatusIcon>(find.descendant(of: key('status-$path'), matching: find.byType(StatusIcon)));
    return const ['Draft', 'Rejected', 'Approved'].where((s) => documentGlyphFor(s) == icon.status).firstOrNull;
  }

  Finder inFilter(String text) => find.descendant(of: key('documents-filter'), matching: find.text(text));

  testWidgets('each document shows its status; the filter shows one status; the menu sets it, ⌘Z takes it back', (
    tester,
  ) async {
    final (:c, nav: _, :ws) = await boot(tester);
    // A new document starts in Draft; one without a status is in Draft too.
    expect(shown(tester, notes), 'Draft');
    expect(shown(tester, 'Orbit/Projects/P-ORB-001 Engine/Resources/Design.md'), 'Draft');
    expect(inFilter('All'), findsOneWidget);

    // Nothing is Approved yet.
    await tester.tap(inFilter('Approved'));
    await tester.pumpAndSettle();
    expect(key('documents-none-in-status'), findsOneWidget);
    expect(key('doc-$notes'), findsNothing);

    // Set status… from the menu: the picker marks the final ones.
    await tester.tap(inFilter('All'));
    await tester.pumpAndSettle();
    await tester.tap(key('doc-$notes'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(key('document-set-status'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('pick-Approved'), matching: find.text('Final: read-only')), findsOneWidget);
    expect(find.descendant(of: key('pick-Draft'), matching: find.text('Final: read-only')), findsNothing);
    await tester.tap(key('pick-Approved'));
    await until(tester, () => key('status-$notes').evaluate().isNotEmpty && shown(tester, notes) == 'Approved');
    expect(
      File('$ws/$notes').readAsStringSync(),
      startsWith('---\nstatus: Approved\nversion: "1.0"\ncreated: 2026-11-12\n'),
    );
    await tester.tap(inFilter('Approved'));
    await tester.pumpAndSettle();
    expect(key('doc-$notes'), findsOneWidget);
    expect(key('doc-Orbit/Projects/P-ORB-001 Engine/Resources/Design.md'), findsNothing);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/documents_status_dark.png'));

    // ⌘Z: back to Draft, so out of this filter.
    await undo(tester);
    await until(tester, () => key('doc-$notes').evaluate().isEmpty);
    expect(File('$ws/$notes').readAsStringSync(), contains('status: Draft'));
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });

  testWidgets('a final document is read-only, with its status above its title; another status makes it editable', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.runAsync(() => c.apply(const SetDocumentStatus(notes, 'Approved')));
    nav.go(const DocTarget(notes));
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('document-status'), matching: find.text('Approved')), findsOneWidget);
    expect(key('document-final'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/document_final_dark.png'));
    // Clicking the text opens nothing to type in.
    await tester.tap(find.text('Steps.'));
    await tester.pumpAndSettle();
    expect(key('block-editor'), findsNothing);
    expect(key('doc-tail'), findsNothing);

    // Back to Draft, from the page: editable again.
    await tester.tap(key('document-status'));
    await tester.pumpAndSettle();
    await tester.tap(key('pick-Draft'));
    await until(tester, () => key('document-final').evaluate().isEmpty);
    expect(File('$ws/$notes').readAsStringSync(), contains('status: Draft'));
    await tester.tap(find.text('Steps.'));
    await tester.pumpAndSettle();
    expect(key('block-editor'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // On its own page, ⌘Z takes back its status change (it changed only this document).
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await undo(tester);
    await until(tester, () => key('document-final').evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Settings lists the document statuses; all but the first can be made final', (tester) async {
    final (:c, :nav, ws: _) = await boot(tester, size: const Size(1600, 4400));
    nav.go(const SettingsTarget());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-team')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-ORB')));
    await tester.pumpAndSettle();
    expect(find.text('Document Statuses'), findsOneWidget);
    for (final s in defaultDocumentStatuses) {
      expect(key('dstatus-$s'), findsOneWidget, reason: s);
    }
    expect(key('final-chip-Approved'), findsOneWidget);
    expect(key('final-chip-Draft'), findsNothing);
    expect(find.descendant(of: key('dstatus-Draft'), matching: find.text('3 documents')), findsOneWidget);
    // Draft is where documents start: never final.
    await tester.tap(key('final-d-Draft'));
    await tester.pumpAndSettle();
    expect(c.workspace!.team('ORB')!.documentFinalStatuses, ['Rejected', 'Approved']);
    // Rejected stops being final.
    await tester.tap(key('final-d-Rejected'));
    await until(tester, () => c.workspace!.team('ORB')!.documentFinalStatuses.length == 1);
    expect(c.workspace!.team('ORB')!.documentFinalStatuses, ['Approved']);
    expect(key('final-chip-Rejected'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a final document gets a new version: it keeps the name, the one before is renamed and struck through, '
      'Compare shows the change, and ⌘Z on its page takes it back', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const old = 'Orbit/Projects/P-ORB-001 Engine/Resources/launch-notes 1.0.md';
    await tester.runAsync(() => c.apply(const SetDocumentStatus(notes, 'Approved')));
    nav.go(const DocTarget(notes));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('document-version')).data, 'v1.0');

    // New version…: a minor or a major revision.
    await tester.tap(key('document-new-version'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('pick-minor'), matching: find.text('1.0 → 1.1')), findsOneWidget);
    expect(find.descendant(of: key('pick-major'), matching: find.text('1.0 → 2.0')), findsOneWidget);
    await tester.tap(key('pick-minor'));
    await until(tester, () => key('document-supersedes').evaluate().isNotEmpty);
    // The page stays on the plain name: the new version, a Draft to write in.
    expect(nav.current, const DocTarget(notes));
    expect(tester.widget<Text>(key('document-version')).data, 'v1.1');
    expect(find.descendant(of: key('document-status'), matching: find.text('Draft')), findsOneWidget);
    expect(key('document-new-version'), findsNothing);
    expect(File('$ws/$old').readAsStringSync(), contains('status: Approved'));
    expect(File('$ws/$notes').readAsStringSync(), contains('supersedes: "[[$old'.replaceFirst('.md', '')));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/document_new_version_dark.png'));

    // Compare with 1.0.
    await tester.tap(key('document-compare'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('compare'), matching: find.text('No changes between 1.0 and 1.1.')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('compare'), findsNothing);

    // The version before: superseded, kept as decided, and a way to the newer one.
    await tester.tap(key('document-supersedes'));
    await tester.pumpAndSettle();
    expect(nav.current, const DocTarget(old));
    expect(key('document-superseded'), findsOneWidget);
    expect(key('document-new-version'), findsNothing);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/document_superseded_dark.png'));
    await tester.tap(key('document-open-newer'));
    await tester.pumpAndSettle();
    expect(nav.current, const DocTarget(notes));

    // In the list: the one before struck through; each with its version.
    nav.openProject('P-ORB-001', tab: ProjectTab.documents);
    await tester.pumpAndSettle();
    expect(key('superseded-$old'), findsOneWidget);
    expect(find.descendant(of: key('version-$notes'), matching: find.text('1.1')), findsOneWidget);
    expect(find.descendant(of: key('version-$old'), matching: find.text('1.0')), findsOneWidget);
    // Its own column, before Created.
    expect(tester.getRect(key('version-$notes')).right, lessThanOrEqualTo(tester.getRect(key('created-$notes')).left));
    expect(find.text('Version'), findsOneWidget);

    // ⌘Z on the new version's page: the version before is back under the plain name.
    nav.go(const DocTarget(notes));
    await tester.pumpAndSettle();
    await undo(tester);
    await until(tester, () => key('document-final').evaluate().isNotEmpty);
    expect(File('$ws/$old').existsSync(), isFalse);
    expect(tester.widget<Text>(key('document-version')).data, 'v1.0');
    await tester.pump(const Duration(seconds: 5));
  });
}
