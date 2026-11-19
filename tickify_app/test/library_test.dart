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
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The Library pages: the workspace's own documents in folders, and each pod's (format/v2.md F-33), against real files;
/// each document with its status (a button), version and dates (F-34, F-35).
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  var tests = 0;
  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(
    WidgetTester tester, {
    void Function(String ws)? prepare,
  }) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_library_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    prepare?.call(ws);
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
    // No documents anywhere: the fixture's (a pod's, a project's) taken out.
    final (:c, :nav, :ws) = await boot(
      tester,
      prepare: (ws) {
        Directory('$ws/Pods/ORB/Library').deleteSync(recursive: true);
        Directory('$ws/Pods/ORB/Projects/P-ORB-001/Library').deleteSync(recursive: true);
      },
    );
    await tester.tap(find.text('Library').first); // every library; each pod has its own below
    await tester.pumpAndSettle();
    expect(nav.current, const LibraryTarget());
    expect(key('library-empty'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_empty_dark.png'));

    // A folder, at the top.
    await tester.tap(key('library-new-folder'));
    await name(tester, 'Notes');
    await until(
      tester,
      () => Directory('$ws/Library/Notes').existsSync() && key('library-Library/Notes').evaluate().isNotEmpty,
    );

    // A document in it, from its ⋯ (no + of its own: the menu has it): it opens to write in.
    await tester.tap(key('library-more-Library/Notes'));
    await tester.pumpAndSettle();
    await tester.tap(key('library-new-document-in'));
    await name(tester, 'Plan');
    await until(tester, () => nav.current == const DocTarget('Library/Notes/Plan.md'));
    expect(find.text('Plan'), findsWidgets); // its title, in the editor

    // Back in the Library: a document at the top too.
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('library-new-document'));
    await name(tester, 'Index');
    await until(tester, () => nav.current == const DocTarget('Library/Index.md'));
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(key('library-Library/Notes/Plan.md'), findsOneWidget); // Notes stayed open
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_dark.png'));

    // Rename the document from its ⋯.
    await tester.tap(key('library-more-Library/Notes/Plan.md'));
    await tester.pumpAndSettle();
    expect(key('library-menu'), findsOneWidget);
    await tester.tap(key('library-rename'));
    await name(tester, 'Roadmap');
    await until(tester, () => key('library-Library/Notes/Roadmap.md').evaluate().isNotEmpty);
    expect(File('$ws/Library/Notes/Roadmap.md').readAsStringSync(), contains('# Roadmap'));

    // A taken name is refused, saying why; Esc leaves the field.
    await tester.tap(key('library-new-document'));
    await name(tester, 'index');
    await until(tester, () => key('library-error').evaluate().isNotEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('library-error'), findsNothing);

    // Trash the folder; ⌘Z brings it back with what was in it.
    await tester.tap(key('library-more-Library/Notes'));
    await tester.pumpAndSettle();
    await tester.tap(key('library-delete'));
    await until(tester, () => key('library-Library/Notes').evaluate().isEmpty);
    expect(Directory('$ws/Library/Notes').existsSync(), isFalse);
    expect(c.notice.value?.text, 'Moved Notes to the trash');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('library-Library/Notes').evaluate().isNotEmpty);
    expect(File('$ws/Library/Notes/Roadmap.md').existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });

  testWidgets('G then L goes to the Library; a Library document lights its row', (tester) async {
    final (:c, :nav, ws: _) = await boot(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(nav.current, const LibraryTarget());
    await tester.runAsync(() => c.apply(const CreateDocument('Library', 'Ideas')));
    nav.go(const DocTarget('Library/Ideas.md'));
    await tester.pumpAndSettle();
    expect(find.text('Ideas'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('drag a document into a folder, a folder into another, back to the top; never into itself; ⌘Z', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.memory.libraryShowsProjects = true; // off until asked for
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
    await drag('Library/Plan.md', 'Library/Notes');
    await until(tester, () => key('library-Library/Notes/Plan.md').evaluate().isNotEmpty);
    expect(File('$ws/Library/Notes/Plan.md').existsSync(), isTrue);
    expect(c.notice.value?.text, 'Moved Plan to Notes');

    // A folder onto itself, or onto what is inside it: nothing happens.
    await drag('Library/Notes', 'Library/Notes/Plan.md');
    expect(Directory('$ws/Library/Notes').existsSync(), isTrue);

    // A folder onto another (held there, the closed folder opens), with what is in it.
    await drag('Library/Notes', 'Library/Archive', hold: const Duration(milliseconds: 800));
    await until(tester, () => key('library-Library/Archive/Notes').evaluate().isNotEmpty);
    expect(File('$ws/Library/Archive/Notes/Plan.md').existsSync(), isTrue);
    expect(key('library-Library/Archive/Notes/Plan.md'), findsOneWidget); // still open, at its new place

    // A document onto its section's heading: back to the top of that library. Empty space takes nothing here (it
    // is no one library's).
    final below = tester.getBottomLeft(key('library-tree')) + const Offset(200, -40);
    await drag('Library/Archive/Notes/Plan.md', below);
    expect(File('$ws/Library/Archive/Notes/Plan.md').existsSync(), isTrue);
    await drag('Library/Archive/Notes/Plan.md', 'section-Library');
    await until(tester, () => key('library-Library/Plan.md').evaluate().isNotEmpty);

    // ⌘Z takes the last move back.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('library-Library/Archive/Notes/Plan.md').evaluate().isNotEmpty);

    // A click still opens and closes a folder, and opens a document.
    await tester.tap(key('library-Library/Archive'));
    await tester.pumpAndSettle();
    expect(key('library-Library/Archive/Notes'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
    'right click (or Control-click) a row: new document or folder there, rename, trash; empty space: at the top',
    (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.memory.libraryShowsProjects = true; // off until asked for
      nav.memory.libraryShowsProjects = true; // off until asked for
      await tester.runAsync(() async {
        await c.apply(const CreateFolder(libraryFolder, 'Notes'));
        await c.apply(const CreateDocument('Library/Notes', 'Plan'));
      });
      nav.memory.openLibraryFolders.add('Library/Notes');
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();
      List<String?> menu() => [
        for (final t in tester.widgetList<Text>(find.descendant(of: key('library-menu'), matching: find.byType(Text))))
          t.data,
      ];

      // A document's menu: new things go beside it, in its folder.
      await tester.tap(key('library-Library/Notes/Plan.md'), buttons: kSecondaryButton);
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
      await until(tester, () => nav.current == const DocTarget('Library/Notes/Beside.md'));
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();

      // Control-click is a right click.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(key('library-Library/Notes'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(key('library-menu'), findsOneWidget);
      expect(key('library-Library/Notes/Plan.md'), findsOneWidget); // the folder did not close
      await tester.tap(key('library-new-folder-in'));
      await name(tester, 'Inner');
      await until(tester, () => key('library-Library/Notes/Inner').evaluate().isNotEmpty);

      // Empty space: new things go at the top of the Library.
      await tester.tapAt(tester.getBottomLeft(key('library-tree')) + const Offset(300, -40), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(menu(), ['New document', 'New folder']);
      await tester.tap(key('library-new-folder-in'));
      await name(tester, 'Top');
      await until(tester, () => key('library-Library/Top').evaluate().isNotEmpty);
      expect(Directory('$ws/Library/Top').existsSync(), isTrue);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('a document\'s status is a button in its column; final ones get a new version; the old one is struck', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.memory.libraryShowsProjects = true; // off until asked for
    const plan = 'Library/Plan.md', old = 'Library/Plan 1.0.md';
    await tester.runAsync(() => c.apply(const CreateDocument(libraryFolder, 'Plan')));
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('library-status-$plan'), matching: find.text('Draft')), findsOneWidget);
    expect(find.descendant(of: key('library-version-$plan'), matching: find.text('1.0')), findsOneWidget);
    expect(find.descendant(of: key('library-created-$plan'), matching: find.text('Nov 12')), findsOneWidget);

    // The button picks the status: the workspace's (it has no pod), the final ones marked.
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

  testWidgets(
    'the combined Library: every library with something in it a section; a change lands in the library its row is in',
    (tester) async {
      const orb = 'Pods/ORB/Library', har = 'Pods/HAR/Library', engine = 'Pods/ORB/Projects/P-ORB-001/Library';
      final (:c, :nav, :ws) = await boot(tester);
      nav.memory.libraryShowsProjects = true; // off until asked for
      nav.memory.libraryShowsProjects = true; // off until asked for
      await tester.runAsync(() async {
        await c.apply(const CreateFolder(libraryFolder, 'Notes'));
        await c.apply(const CreateDocument('Library/Notes', 'Plan'));
        await c.apply(const CreateDocument(libraryFolder, 'Index'));
        await c.apply(const CreateFolder(orb, 'Research'));
        await c.apply(const CreateDocument('$orb/Research', 'Interviews'));
      });
      c.notice.value = null; // of the last of those
      nav.memory.openLibraryFolders.add('Library/Notes');
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();

      // The workspace's, then each pod's by name, a project's under its pod. Harbor has nothing in its library: no
      // section (its own Library, in the sidebar, is where its first document is made).
      expect(key('library-section-$har'), findsNothing);
      for (final section in [libraryFolder, orb, engine]) {
        expect(key('library-section-$section'), findsOneWidget);
      }
      for (final path in ['Library/Notes/Plan.md', 'Library/Index.md', '$orb/Vision.md', '$engine/Design.md']) {
        expect(key('library-$path'), findsOneWidget);
      }
      expect(find.text('Nothing here yet'), findsNothing);
      expect(find.text('5 documents · 2 folders'), findsOneWidget);
      double top(String k) => tester.getTopLeft(key('library-$k')).dy;
      expect(top('section-Library') < top('section-$orb'), isTrue);
      expect(top('section-$orb') < top('$orb/Vision.md') && top('$orb/Vision.md') < top('section-$engine'), isTrue);
      await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_combined_dark.png'));

      // A pod's document's status: its file changes.
      await tester.tap(key('library-status-$orb/Vision.md'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: key('picker'), matching: find.text('Approved')));
      await until(tester, () => c.workspace!.notes['$orb/Vision.md']?.string('status') == 'Approved');
      expect(File('$ws/$orb/Vision.md').readAsStringSync(), contains('status: Approved'));

      // Harbor's first document (made in its own Library): its section shows, between the workspace's and Orbit's.
      await tester.runAsync(() => c.apply(const CreateDocument(har, 'Berths')));
      c.notice.value = null;
      await tester.pumpAndSettle();
      expect(top('section-Library') < top('section-$har') && top('section-$har') < top('section-$orb'), isTrue);
      expect(key('library-$har/Berths.md'), findsOneWidget);

      // A heading's + makes something in its library.
      await tester.tap(key('library-section-add-$har'));
      await tester.pumpAndSettle();
      await tester.tap(key('library-new-folder-in'));
      await name(tester, 'Charts');
      await until(tester, () => key('library-$har/Charts').evaluate().isNotEmpty);
      expect(Directory('$ws/$har/Charts').existsSync(), isTrue);

      // The page's New document goes where the cursor is: on Harbor's folder (clicked), so Harbor's library.
      await tester.tap(key('library-$har/Charts'));
      await tester.pumpAndSettle();
      await tester.tap(key('library-new-document'));
      await tester.pumpAndSettle();
      expect(key('library-draft-$har'), findsOneWidget); // the field shows where
      await name(tester, 'Tides');
      await until(tester, () => nav.current == const DocTarget('$har/Tides.md'));
      expect(File('$ws/$har/Tides.md').existsSync(), isTrue);
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();

      Future<void> drag(String what, String to) async {
        final g = await tester.startGesture(tester.getCenter(key('library-$what')), kind: PointerDeviceKind.mouse);
        await g.moveBy(const Offset(0, 12));
        await tester.pump();
        final at = tester.getCenter(key('library-$to'));
        await g.moveTo(at);
        await tester.pump();
        await g.moveTo(at + const Offset(1, 0));
        await tester.pump();
        await g.up();
        await tester.pumpAndSettle();
      }

      Future<void> undo() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      }

      // A drag onto another section's heading moves the file to that library; ⌘Z brings it back.
      await drag('Library/Index.md', 'section-$orb');
      await until(tester, () => key('library-$orb/Index.md').evaluate().isNotEmpty);
      expect(File('$ws/$orb/Index.md').existsSync(), isTrue);
      expect(File('$ws/Library/Index.md').existsSync(), isFalse);
      await undo();
      await until(tester, () => key('library-Library/Index.md').evaluate().isNotEmpty);
      expect(File('$ws/Library/Index.md').existsSync(), isTrue);

      // Onto a folder in another library, a folder and all: into it.
      await drag('Library/Notes', '$orb/Research');
      await until(tester, () => key('library-$orb/Research/Notes').evaluate().isNotEmpty);
      expect(File('$ws/$orb/Research/Notes/Plan.md').existsSync(), isTrue);
      await undo();
      await until(tester, () => key('library-Library/Notes').evaluate().isNotEmpty);

      // The last things dragged out of a pod's library: its section goes; ⌘Z brings back what left last, and it.
      for (final what in ['Berths.md', 'Tides.md', 'Charts']) {
        expect(key('library-section-$har'), findsOneWidget);
        await drag('$har/$what', 'section-Library');
        await until(tester, () => key('library-Library/$what').evaluate().isNotEmpty);
      }
      expect(File('$ws/Library/Tides.md').existsSync(), isTrue);
      expect(key('library-section-$har'), findsNothing);
      await undo();
      await until(tester, () => key('library-$har/Charts').evaluate().isNotEmpty);
      expect(key('library-section-$har'), findsOneWidget);

      // A heading folds its section (a pod's: its projects' too), remembered while the workspace is open.
      await tester.tap(key('library-section-$orb'));
      await tester.pumpAndSettle();
      expect(key('library-$orb/Vision.md'), findsNothing);
      expect(key('library-section-$engine'), findsNothing);
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      nav.go(const LibraryTarget());
      await tester.pumpAndSettle();
      expect(key('library-section-$orb'), findsOneWidget);
      expect(key('library-$orb/Vision.md'), findsNothing);
      c.notice.value = null; // the undo's
      await tester.pumpAndSettle();
      await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_combined_folded_dark.png'));

      // The keyboard: J and K walk headings and rows, → unfolds, ← folds, Enter opens.
      for (var k = 0; k < 20; k++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // on Orbit, the last row: unfolds
      await tester.pumpAndSettle();
      expect(key('library-$orb/Vision.md'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(key('library-$orb/Vision.md'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ); // Research (open since the drop into it)
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ); // Interviews
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ); // Vision
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(nav.current, const DocTarget('$orb/Vision.md'));
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('the header\'s Pods and Projects toggles hide those libraries and show them again', (tester) async {
    const orb = 'library-section-Pods/ORB/Library', engine = 'library-section-Pods/ORB/Projects/P-ORB-001/Library';
    final (:c, :nav, :ws) = await boot(tester);
    await tester.runAsync(() => c.apply(const CreateDocument(libraryFolder, 'Index')));
    c.notice.value = null;
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    // At first the pods' own libraries show and their projects' don't.
    expect(key(orb), findsOneWidget);
    expect(key(engine), findsNothing);
    int inSidebar() => sidebarEntries(
      c.workspace!,
      libraryPods: nav.memory.libraryShowsPods,
      libraryProjects: nav.memory.libraryShowsProjects,
    ).firstWhere((e) => e.label == 'Library' && e.pod == null).count!;
    expect(inSidebar(), 2);
    await tester.tap(key('library-show-projects'));
    await tester.pumpAndSettle();
    expect(key(engine), findsOneWidget);
    expect(find.text('3 documents'), findsOneWidget);
    expect(inSidebar(), 3); // the sidebar's row counts what is shown
    await tester.tap(key('library-show-projects'));
    await tester.pumpAndSettle();
    expect(key(orb), findsOneWidget);
    expect(key(engine), findsNothing);
    expect(find.text('2 documents'), findsOneWidget); // the header counts what is shown
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_no_projects_dark.png'));
    // Pods off: the workspace's alone; the Projects toggle goes with them.
    await tester.tap(key('library-show-pods'));
    await tester.pumpAndSettle();
    expect(key(orb), findsNothing);
    expect(key(engine), findsNothing);
    expect(key('library-show-projects'), findsNothing);
    expect(key('library-Library/Index.md'), findsOneWidget);
    expect(find.text('1 document'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/library_workspace_only_dark.png'));
    // Remembered while the app is open.
    nav.go(const WorkspaceTarget());
    await tester.pumpAndSettle();
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(key(orb), findsNothing);
    await tester.tap(key('library-show-pods'));
    await tester.pumpAndSettle();
    expect(key(orb), findsOneWidget); // projects are still off
    expect(key(engine), findsNothing);
    await tester.tap(key('library-show-projects'));
    await tester.pumpAndSettle();
    expect(key(engine), findsOneWidget);
    // One pod's own Library has no toggles.
    nav.go(const LibraryTarget('ORB'));
    await tester.pumpAndSettle();
    expect(key('library-show-pods'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
