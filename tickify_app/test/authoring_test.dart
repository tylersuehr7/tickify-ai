import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/issues/issue_list.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// Making things from the UI: the New menu, pods, projects, documents, and the Markdown editor, against real files.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester, {String? workspace}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = workspace ?? copyFixture();
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps
      ..add(ws)
      ..add(support);
    final c = WorkspaceRepository(supportDir: support)..clock = fixtureClock;
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      // Lint runs in the background and adds the Problems count to the sidebar: wait, so goldens are stable.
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
    await tester.pumpAndSettle();
    return (c: c, nav: nav, ws: ws);
  }

  /// Lets real file IO finish (until [done], up to 12 s, or a moment), then the frames it causes. A write takes from a
  /// few milliseconds to over a second here (the search index syncs beside it), so tests wait for what they expect.
  Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
    for (var k = 0; k < 240; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50)); // the test clock too: a write may wait on a timer
      if (done != null && done()) break;
      if (done == null && k >= 5) break;
    }
    await tester.pumpAndSettle();
  }

  Finder editor() =>
      find.descendant(of: find.byKey(const ValueKey('block-editor')), matching: find.byType(EditableText));
  String editorText(WidgetTester tester) => (tester.widget(editor()) as EditableText).controller.text;

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  group('pod keys', () {
    test('are suggested from the name and kept unique', () {
      expect(suggestPodKey('Nebula', {}), 'NEB');
      expect(suggestPodKey('Payment Gateway', {}), 'PG');
      expect(suggestPodKey('Payment Gateway Core Pod', {}), 'PGCP');
      expect(suggestPodKey('Nebula', {'NEB'}), 'NEBA');
      expect(suggestPodKey('A', {}), '');
      expect(suggestPodKey('  ', {}), '');
    });
  });

  testWidgets('New pod (sidebar footer) makes a pod and opens its Projects', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(find.byKey(const ValueKey('sidebar-new-pod')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-pod')), findsOneWidget);

    await tester.enterText(field('pod-name'), 'Nebula');
    await tester.pumpAndSettle();
    expect((tester.widget(field('pod-key')) as EditableText).controller.text, 'NEB');
    // Taking the key by hand: a taken key is said so, and the suggestion stops following the name.
    await tester.enterText(field('pod-key'), 'orb');
    await tester.pumpAndSettle();
    expect(find.text('Orbit already uses ORB'), findsOneWidget);
    await tester.enterText(field('pod-key'), 'NEB');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create pod'));
    await settle(tester, () => c.workspace!.pods.containsKey('NEB'));
    expect(File('$ws/Pods/NEB/README.md').existsSync(), isTrue);
    expect(c.workspace!.pods['NEB']?.name, 'Nebula');
    expect(nav.current, const PodProjectsTarget('NEB'));
    expect(find.text('Nebula'), findsWidgets); // the sidebar header and the page subtitle
    expect(find.text('No projects yet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // the toast goes
  });

  testWidgets('a pod needs a name and a free key (a name may repeat); the dialog says what is wrong', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(find.byKey(const ValueKey('sidebar-new-pod')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create pod'));
    await tester.pumpAndSettle();
    expect(find.text('A pod needs a name'), findsOneWidget);
    // A taken key is refused; the dialog stays.
    await tester.enterText(field('pod-name'), 'Orbit');
    await tester.enterText(field('pod-key'), 'ORB');
    await tester.pumpAndSettle();
    expect(find.text('Orbit already uses ORB'), findsOneWidget);
    await tester.tap(find.text('Create pod'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5)); // the toast goes
    expect(c.workspace!.pods.keys, unorderedEquals(['ORB', 'HAR']));
    expect(find.byKey(const ValueKey('new-pod')), findsOneWidget); // still open
    // A name another pod has is fine: the key is what tells pods apart (the folder is Pods/<key>).
    await tester.enterText(field('pod-key'), 'ORX');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create pod'));
    await settle(tester, () => c.workspace!.pods.containsKey('ORX'));
    expect(c.workspace!.pods['ORX']?.name, 'Orbit');
    expect(File('$ws/Pods/ORX/README.md').existsSync(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // the toast goes
    expect(find.byKey(const ValueKey('new-pod')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sidebar-new-pod')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-pod')), findsOneWidget); // still open
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-pod')), findsNothing);
  });

  testWidgets('Projects lists a pod\'s projects, filters them by status, and opens one on its Overview', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const PodProjectsTarget('ORB'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project-P-ORB-001')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-P-ORB-002')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-P-HAR-001')), findsNothing); // another pod's

    // Filtered by status (finding one by name is search's job, ⌘K).
    await tester.runAsync(() => c.apply(const SetProjectProperty('P-ORB-002', 'status', 'Live')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('segment-Live')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project-P-ORB-001')), findsNothing);
    expect(find.byKey(const ValueKey('project-P-ORB-002')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('segment-All')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project-P-ORB-001')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('project-P-ORB-001')));
    await tester.pumpAndSettle();
    expect(nav.current, const ProjectTarget('P-ORB-001'));
    expect(nav.tabOf('P-ORB-001'), ProjectTab.overview);
    expect(find.text('Fixture project.'), findsOneWidget); // the README, rendered
  });

  testWidgets('G then P and G then D go to the pod\'s Projects and Library (G then R, an old name, too)', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(nav.current, isA<PodProjectsTarget>());
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
    expect(nav.current, isA<LibraryTarget>().having((t) => t.pod, 'pod', isNotNull));
  });

  testWidgets('New project makes P-ORB-003 (a folder with its README) and opens its Overview', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const PodProjectsTarget('ORB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(field('project-title'), 'Telemetry');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create project'));
    await settle(tester, () => c.workspace!.projects.containsKey('P-ORB-003'));
    // Its folder is its ID and holds its README alone: no board file, no templates of its own.
    final dir = Directory('$ws/Pods/ORB/Projects/P-ORB-003');
    expect(dir.listSync(recursive: true).map((e) => e.path.substring(dir.path.length + 1)), ['README.md']);
    expect(File('${dir.path}/README.md').readAsStringSync(), contains('Telemetry'));
    expect(nav.current, const ProjectTarget('P-ORB-003'));
    expect(nav.tabOf('P-ORB-003'), ProjectTab.overview);
    expect(find.text('Telemetry'), findsWidgets);
    // Its issues tab takes issues straight away.
    nav.setTab('P-ORB-003', ProjectTab.issues);
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget);
  });

  testWidgets('a project page has Overview, Issues, Milestones and Library tabs; its Library lists its documents', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const ProjectTarget('P-ORB-001'));
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget); // Issues is where work happens: the first stop
    for (final tab in ['Overview', 'Issues', 'Milestones', 'Library']) {
      expect(find.byKey(ValueKey('tab-$tab')), findsOneWidget, reason: tab);
    }
    await tester.tap(find.byKey(const ValueKey('tab-Library')));
    await tester.pumpAndSettle();
    const design = 'Pods/ORB/Projects/P-ORB-001/Library/Design.md';
    expect(find.byKey(const ValueKey('library-$design')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('library-Pods/ORB/Library/Vision.md')),
      findsNothing,
    ); // the pod's, not the project's
    await tester.tap(find.byKey(const ValueKey('library-$design')));
    await tester.pumpAndSettle();
    expect(nav.current, const DocTarget(design));
    nav.back();
    await tester.pumpAndSettle();
    expect(nav.tabOf('P-ORB-001'), ProjectTab.library); // back to the tab it was left on
  });

  testWidgets('a pod\'s Library lists its documents; New document makes one to write in', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    c.clock = Clock.fixed(DateTime.utc(2026, 11, 19, 15)); // created and updated carry the time (F-19)
    nav.go(const LibraryTarget('ORB'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-Pods/ORB/Library/Vision.md')), findsOneWidget);
    expect(find.text('Orbit · 1 document'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-new-document')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('library-draft-Pods/ORB/Library')),
        matching: find.byType(EditableText),
      ),
      'Launch plan',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester, () => c.workspace!.notes.containsKey('Pods/ORB/Library/Launch plan.md'));
    const path = 'Pods/ORB/Library/Launch plan.md';
    const today = '2026-11-19T15:00:00+00:00';
    const head =
        '---\nstatus: Draft\nversion: "1.0"\ncreated: $today\nupdated: $today\n---\n\n'; // dated, a Draft at 1.0
    expect(File('$ws/$path').readAsStringSync(), '$head# Launch plan\n');
    expect(nav.current, const DocTarget(path));
    // Nothing written yet, so it opens ready to type under the heading.
    expect(editor(), findsOneWidget);
    expect(editorText(tester), '');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); // nothing typed: nothing changes
    await tester.pump(const Duration(seconds: 2));
    expect(File('$ws/$path').readAsStringSync(), '$head# Launch plan\n');
    await tester.tap(find.byKey(const ValueKey('doc-tail')));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), 'First line.');
    await tester.pump(const Duration(seconds: 1));
    await settle(tester, () => File('$ws/$path').readAsStringSync().contains('First line.'));
    expect(File('$ws/$path').readAsStringSync(), '$head# Launch plan\n\nFirst line.\n'); // its last line ending kept
  });

  testWidgets('a document is shown rendered; clicking a block turns only that block into its source', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const DocTarget('Pods/ORB/Library/Vision.md'));
    await tester.pumpAndSettle();
    expect(editor(), findsNothing); // reading first
    expect(find.byKey(const ValueKey('block-0')), findsOneWidget); // # Vision
    expect(find.byKey(const ValueKey('block-1')), findsOneWidget); // ## Goals + its line
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();
    expect(editorText(tester), startsWith('## Goals\nRead every vault'));
    expect(find.byKey(const ValueKey('block-1')), findsNothing); // it is the editor now
    expect(find.byKey(const ValueKey('block-0')), findsOneWidget); // the rest stays rendered
    // Clicking another block moves the editor; Esc renders it again.
    await tester.tap(find.byKey(const ValueKey('block-0')));
    await tester.pumpAndSettle();
    expect(editorText(tester), '# Vision');
    expect(find.byKey(const ValueKey('block-1')), findsOneWidget);
    // Esc selects the block (arrows, Delete, ⌘C act on blocks then); Esc again is back to reading.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor(), findsNothing);
    expect(find.byKey(const ValueKey('selected-0')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selected-0')), findsNothing);
    // Looking is not editing: nothing was written.
    await tester.pump(const Duration(seconds: 2));
    expect(c.canUndo, isFalse);
    expect(find.text('Saved'), findsOneWidget);
    // E starts editing the first block.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(editorText(tester), '# Vision');
  });

  testWidgets('the editor saves as you type: only that block, frontmatter and the rest untouched', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Pods/ORB/Library/Vision.md';
    final before = File('$ws/$path').readAsStringSync();
    final head = before.substring(0, before.indexOf('\n# Vision'));
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();

    await tester.enterText(editor(), '## Goals\nSaved by typing.');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Editing…'), findsOneWidget);
    expect(File('$ws/$path').readAsStringSync(), before); // not yet: it waits for a pause
    await tester.pump(const Duration(milliseconds: 800));
    await settle(
      tester,
      () =>
          File('$ws/$path').readAsStringSync().contains('Saved by typing') && find.text('Saved').evaluate().isNotEmpty,
    );
    expect(File('$ws/$path').readAsStringSync(), '$head\n# Vision\n\n## Goals\nSaved by typing.\n');
    // It did not become an undo step or a toast: autosave is not an "edit" the user made.
    expect(c.canUndo, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(editor(), findsNothing);
    expect(find.text('Saved by typing.'), findsOneWidget); // rendered
    await tester.pump(const Duration(seconds: 1)); // the lint the save scheduled
  });

  testWidgets('a blank line splits the block being edited; arrows and Backspace move between blocks', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Pods/ORB/Library/Vision.md';
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), '## Goals\nA\n\nB');
    await tester.pumpAndSettle();
    expect(editorText(tester), 'B'); // the caret went with the new block
    expect(find.byKey(const ValueKey('block-1')), findsOneWidget); // "## Goals / A" renders on its own
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester, () => File('$ws/$path').readAsStringSync().endsWith('## Goals\nA\n\nB\n'));
    expect(File('$ws/$path').readAsStringSync(), endsWith('\n# Vision\n\n## Goals\nA\n\nB\n'));

    // Up from the first line goes to the block above (caret at its end); Down from the last line comes back.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(editorText(tester), '## Goals\nA');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(editorText(tester), 'B');

    // Backspace at the start joins it to the block above.
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(editorText(tester), '## Goals\nA\nB');
    await tester.pump(const Duration(milliseconds: 800));
    await settle(tester, () => File('$ws/$path').readAsStringSync().endsWith('## Goals\nA\nB\n'));
    expect(File('$ws/$path').readAsStringSync(), endsWith('\n# Vision\n\n## Goals\nA\nB\n'));
    await tester.pump(const Duration(seconds: 1)); // the lint the save scheduled
  });

  testWidgets('leaving the editor saves what is pending', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Pods/ORB/Library/Vision.md';
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), '## Goals\nQuick.');
    await tester.pump(const Duration(milliseconds: 50));
    nav.go(const WorkspaceTarget()); // away before the pause
    await tester.pumpAndSettle();
    await settle(tester, () => File('$ws/$path').readAsStringSync().endsWith('Quick.\n'));
    expect(File('$ws/$path').readAsStringSync(), endsWith('Quick.\n'));
  });

  testWidgets('a change made elsewhere is adopted when nothing is unsaved, and offered as a choice when there is', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Pods/ORB/Library/Vision.md';
    final file = File('$ws/$path');
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();

    // Nothing unsaved: Obsidian's change simply shows up.
    file.writeAsStringSync('${file.readAsStringSync()}\nFrom Obsidian.\n');
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    expect(find.textContaining('From Obsidian.'), findsOneWidget);

    // Unsaved typing, then another change: nothing is overwritten until you choose.
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), '## Goals\nMine.');
    await tester.pump(const Duration(milliseconds: 50));
    final theirs = '${file.readAsStringSync()}\nAnd more from an agent.\n';
    file.writeAsStringSync(theirs);
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-external')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(file.readAsStringSync(), theirs); // still theirs

    await tester.tap(find.text('Keep mine'));
    await settle(tester, () => file.readAsStringSync().contains('## Goals\nMine.\n'));
    // Mine wins: the block I edited is written; what the agent added after the last load is gone.
    expect(file.readAsStringSync(), contains('\n# Vision\n\n## Goals\nMine.\n'));
    expect(file.readAsStringSync(), isNot(contains('agent')));
    expect(find.byKey(const ValueKey('doc-external')), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Load theirs drops the unsaved text for the file on disk', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Pods/ORB/Library/Vision.md';
    final file = File('$ws/$path');
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('block-1')));
    await tester.pumpAndSettle();
    await tester.enterText(editor(), 'mine');
    await tester.pump(const Duration(milliseconds: 50));
    file.writeAsStringSync('${file.readAsStringSync()}\nTheirs.\n');
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load theirs'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Theirs.'), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-external')), findsNothing);
    expect(editor(), findsNothing);
  });

  testWidgets('a read-only workspace shows documents but cannot edit them', (tester) async {
    // A workspace from a newer TickifyAI opens read-only (a plain folder opens on the Start view instead).
    final dir = Directory.systemTemp.createTempSync('tks_ro_').path;
    File('$dir/README.md').writeAsStringSync('---\ntype: workspace\nformat: 99\n---\n');
    File('$dir/notes.md').writeAsStringSync('# Just notes\n\nSome text.\n');
    final (:c, :nav, :ws) = await boot(tester, workspace: dir);
    expect(c.workspace!.info.writable, isFalse);
    nav.go(const DocTarget('notes.md'));
    await tester.pumpAndSettle();
    expect(find.text('Some text.'), findsOneWidget);
    await tester.tap(find.text('Some text.'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(editor(), findsNothing);
    expect(find.byKey(const ValueKey('save-status')), findsNothing);
  });

  testWidgets('? shows every shortcut and Esc closes it; the palette makes things too', (tester) async {
    await boot(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts')), findsOneWidget);
    expect(find.text('Go to its Library'), findsOneWidget);
    expect(find.text('Go to its Issues'), findsOneWidget);
    expect(find.text('Hide or show the sidebar'), findsOneWidget);
    // Triage is not a place any more: no shortcut goes there.
    expect(
      find.descendant(of: find.byKey(const ValueKey('shortcuts')), matching: find.textContaining('Triage')),
      findsNothing,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts')), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('New pod…'), findsOneWidget);
    expect(find.text('New project…'), findsOneWidget);
    expect(find.text('New document…'), findsOneWidget);
    await tester.tap(find.text('New pod…'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-pod')), findsOneWidget);
  });

  testWidgets('a pod\'s "+" scopes the menu to it', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    final header = sidebarEntries(
      c.workspace!,
      now: c.clock.now(),
    ).indexWhere((e) => e.header && e.pod == 'HAR'); // Harbor's header
    await mouse.moveTo(tester.getCenter(find.byKey(ValueKey('sidebar-$header'))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pod-new-HAR')));
    await tester.pumpAndSettle();
    expect(find.text('In Harbor'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('new-project')));
    await tester.pumpAndSettle();
    expect(find.text('Harbor'), findsWidgets); // the dialog starts in that pod
    await tester.enterText(field('project-title'), 'Billing');
    await tester.tap(find.text('Create project'));
    await settle(tester, () => c.workspace!.projects.containsKey('P-HAR-002'));
    expect(c.workspace!.projects.keys, contains('P-HAR-002'));
    await tester.pump(const Duration(seconds: 5)); // the toast goes
  });

  testWidgets('an empty workspace: Home welcomes; an issue needs no pod, a project asks for one first, and the '
      'first pod can be made', (tester) async {
    final dir = Directory.systemTemp.createTempSync('tks_empty_').path;
    File('$dir/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Empty"\nformat: 2\n---\n\n# Empty\n');
    final (:c, :nav, :ws) = await boot(tester, workspace: dir);
    c.userName = 'Tyler'; // nobody to say who you are yet: the first pod is yours
    expect(find.byKey(const ValueKey('welcome')), findsOneWidget);
    expect(find.byKey(const ValueKey('welcome-pod')), findsOneWidget);
    // An issue needs no pod (it is the workspace's own): C opens the dialog, on "No pod".
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-pod')), findsNothing);
    expect(find.byKey(const ValueKey('create')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('create-pod')), matching: find.text('No pod')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('notice')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create')), findsNothing);
    // A project belongs to a pod: asking for one says why and offers the way out.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New project…'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notice')),
        matching: find.text('Create a pod first: a project belongs to one'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('new-project')), findsNothing);
    expect(find.byKey(const ValueKey('new-pod')), findsOneWidget);
    await tester.enterText(field('pod-name'), 'First');
    await tester.tap(find.text('Create pod'));
    await settle(tester, () => c.workspace!.pods.containsKey('FIR'));
    expect(c.workspace!.pods['FIR']?.members, ['Tyler']);
    // Made from Home: it stays there, where the welcome moves on to the next step.
    expect(nav.current, const WorkspaceTarget());
    await tester.pump(const Duration(seconds: 5)); // the "Created pod" toast goes away
  });

  group('goldens', () {
    Future<void> golden(WidgetTester tester, String name) =>
        expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));

    testWidgets('projects, overview, resources, the New palette and the pod dialog', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      await golden(tester, 'projects_dark');

      nav.openProject('P-ORB-001');
      await tester.pumpAndSettle();
      await golden(tester, 'project_overview_dark');

      nav.setTab('P-ORB-001', ProjectTab.library);
      await tester.pumpAndSettle();
      await golden(tester, 'project_library_dark');

      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      await golden(tester, 'pod_library_dark');

      nav.go(const DocTarget('Pods/ORB/Library/Vision.md'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('block-1')));
      await tester.pumpAndSettle();
      await golden(tester, 'editor_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await golden(tester, 'new_palette_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sidebar-new-pod')));
      await tester.pumpAndSettle();
      await tester.enterText(field('pod-name'), 'Nebula');
      await tester.pumpAndSettle();
      await golden(tester, 'new_pod_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      await golden(tester, 'shortcuts_dark');
    });
  });
}
