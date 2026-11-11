import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/state/controller.dart';
import 'package:tickify_app/state/nav.dart';
import 'package:tickify_app/views/authoring_dialogs.dart';
import 'package:tickify_app/views/home.dart';
import 'package:tickify_app/views/issue_list.dart';
import 'package:tickify_app/views/main_views.dart';
import 'package:tickify_app/views/shell.dart';

import 'controller_test.dart' show copyFixture;

/// Making things from the UI: the New menu, teams, projects, documents, and the Markdown editor, against real files.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<({WorkspaceController c, Nav nav, String ws})> boot(WidgetTester tester, {String? workspace}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = workspace ?? copyFixture();
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps
      ..add(ws)
      ..add(support);
    final c = WorkspaceController(supportDir: support);
    await tester.runAsync(() => c.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(
          controller: c,
          nav: nav,
          main: mainViews(c, nav, () => Home(controller: c, nav: nav)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (c: c, nav: nav, ws: ws);
  }

  /// Lets real file IO finish (until [done], or a moment), then the frames it causes. A write takes anywhere from a
  /// few to several hundred milliseconds here (the search index syncs beside it), so tests wait for what they expect.
  Future<void> settle(WidgetTester tester, [bool Function()? done]) async {
    for (var k = 0; k < 60; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (done != null && done()) break;
      if (done == null && k >= 5) break;
    }
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  group('team keys', () {
    test('are suggested from the name and kept unique', () {
      expect(suggestTeamKey('Nebula', {}), 'NEB');
      expect(suggestTeamKey('Payment Gateway', {}), 'PG');
      expect(suggestTeamKey('Payment Gateway Core Team', {}), 'PGCT');
      expect(suggestTeamKey('Nebula', {'NEB'}), 'NEBA');
      expect(suggestTeamKey('A', {}), '');
      expect(suggestTeamKey('  ', {}), '');
    });
  });

  testWidgets('the New menu lists what you can make; New team makes a team and opens its Projects', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(find.byKey(const ValueKey('sidebar-new')));
    await tester.pumpAndSettle();
    for (final k in ['issue', 'project', 'document', 'team']) {
      expect(find.byKey(ValueKey('new-$k')), findsOneWidget, reason: k);
    }
    expect(find.text('C'), findsWidgets); // New issue shows its shortcut
    await tester.tap(find.byKey(const ValueKey('new-team')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-team')), findsOneWidget); // the dialog now, not the menu item

    await tester.enterText(field('team-name'), 'Nebula');
    await tester.pumpAndSettle();
    expect((tester.widget(field('team-key')) as EditableText).controller.text, 'NEB');
    // Taking the key by hand: a taken key is said so, and the suggestion stops following the name.
    await tester.enterText(field('team-key'), 'orb');
    await tester.pumpAndSettle();
    expect(find.text('Orbit already uses ORB'), findsOneWidget);
    await tester.enterText(field('team-key'), 'NEB');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create team'));
    await settle(tester, () => c.workspace!.teams.containsKey('NEB'));
    expect(File('$ws/Nebula/README.md').existsSync(), isTrue);
    expect(c.workspace!.teams['NEB']?.name, 'Nebula');
    expect(nav.current, const TeamProjectsTarget('NEB'));
    expect(find.text('Nebula'), findsWidgets); // the sidebar header and the page subtitle
    expect(find.text('No projects in Nebula yet'), findsOneWidget);
  });

  testWidgets('a team needs a name and a free key; the dialog says what is wrong', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(find.byKey(const ValueKey('sidebar-new-team')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create team'));
    await tester.pumpAndSettle();
    expect(find.text('A team needs a name'), findsOneWidget);
    await tester.enterText(field('team-name'), 'Orbit');
    await tester.enterText(field('team-key'), 'ORX');
    await tester.tap(find.text('Create team'));
    await settle(tester, () => find.textContaining('already exists').evaluate().isNotEmpty);
    expect(find.textContaining('already exists'), findsWidgets); // the folder is taken: in the dialog and the toast
    expect(Directory('$ws/Orbit 2').existsSync(), isFalse);
    expect(find.byKey(const ValueKey('new-team')), findsOneWidget); // still open
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-team')), findsNothing);
  });

  testWidgets('Projects lists a team\'s projects, filters them, and opens one on its Overview', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const TeamProjectsTarget('ORB'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project-P-ORB-001')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-P-ORB-002')), findsOneWidget);
    expect(find.byKey(const ValueKey('project-P-HAR-001')), findsNothing); // another team's

    await tester.enterText(field('projects-filter'), 'docs');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project-P-ORB-001')), findsNothing);
    expect(find.byKey(const ValueKey('project-P-ORB-002')), findsOneWidget);
    await tester.enterText(field('projects-filter'), 'nothing like it');
    await tester.pumpAndSettle();
    expect(find.text('No projects match'), findsOneWidget);
    await tester.enterText(field('projects-filter'), '');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('project-P-ORB-001')));
    await tester.pumpAndSettle();
    expect(nav.current, const ProjectTarget('P-ORB-001'));
    expect(nav.tabOf('P-ORB-001'), ProjectTab.overview);
    expect(find.text('Fixture project.'), findsOneWidget); // the README, rendered
  });

  testWidgets('G then P and G then R go to the team\'s Projects and Resources', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const TriageTarget('ORB'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.pumpAndSettle();
    expect(nav.current, isA<TeamProjectsTarget>());
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pumpAndSettle();
    expect(nav.current, isA<TeamResourcesTarget>());
  });

  testWidgets('New project makes P-ORB-003 with its files and opens its Overview', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const TeamProjectsTarget('ORB'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.enterText(field('project-title'), 'Telemetry');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create project'));
    await settle(tester, () => c.workspace!.projects.containsKey('P-ORB-003'));
    final dir = '$ws/Orbit/Projects/P-ORB-003 Telemetry';
    for (final f in ['README.md', 'Board.base', 'Templates/Issue.md']) {
      expect(File('$dir/$f').existsSync(), isTrue, reason: f);
    }
    expect(nav.current, const ProjectTarget('P-ORB-003'));
    expect(nav.tabOf('P-ORB-003'), ProjectTab.overview);
    expect(find.text('Telemetry'), findsWidgets);
    // Its issues tab takes issues straight away.
    nav.setTab('P-ORB-003', ProjectTab.issues);
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget);
  });

  testWidgets('a project page has Overview, Issues and Resources tabs; Resources lists its documents', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const ProjectTarget('P-ORB-001'));
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget); // Issues is where work happens: the first stop
    for (final tab in ['Overview', 'Issues', 'Resources']) {
      expect(find.byKey(ValueKey('tab-$tab')), findsOneWidget, reason: tab);
    }
    await tester.tap(find.byKey(const ValueKey('tab-Resources')));
    await tester.pumpAndSettle();
    const design = 'Orbit/Projects/P-ORB-001 Engine/Resources/Design.md';
    expect(find.byKey(const ValueKey('doc-$design')), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-Orbit/Resources/Vision.md')), findsNothing); // the team's, not the project's
    await tester.tap(find.byKey(const ValueKey('doc-$design')));
    await tester.pumpAndSettle();
    expect(nav.current, const DocTarget(design));
    nav.back();
    await tester.pumpAndSettle();
    expect(nav.tabOf('P-ORB-001'), ProjectTab.resources); // back to the tab it was left on
  });

  testWidgets('team Resources groups the team\'s documents and each project\'s; New document makes one to write in', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const TeamResourcesTarget('ORB'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-Orbit/Resources/Vision.md')), findsOneWidget);
    expect(find.byKey(const ValueKey('doc-Orbit/Projects/P-ORB-001 Engine/Resources/Design.md')), findsOneWidget);
    expect(find.text('P-ORB-001 Engine'), findsWidgets); // the group heading
    await tester.enterText(field('resources-filter'), 'vision');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-Orbit/Projects/P-ORB-001 Engine/Resources/Design.md')), findsNothing);
    await tester.enterText(field('resources-filter'), '');
    await tester.pumpAndSettle();

    await tester.tap(find.text('New document'));
    await tester.pumpAndSettle();
    expect(find.text('Orbit · Resources'), findsOneWidget); // where it will go
    await tester.enterText(field('doc-title'), 'Launch plan');
    await tester.tap(find.text('Create document'));
    await settle(tester, () => c.workspace!.notes.containsKey('Orbit/Resources/Launch plan.md'));
    const path = 'Orbit/Resources/Launch plan.md';
    expect(File('$ws/$path').readAsStringSync(), '# Launch plan\n');
    expect(nav.current, const DocTarget(path));
    // Nothing written yet, so it opens for writing.
    expect(find.byKey(const ValueKey('doc-editor')), findsOneWidget);
  });

  testWidgets('the editor saves as you type: only the body, frontmatter untouched, and Esc goes back to reading', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Orbit/Resources/Vision.md';
    final before = File('$ws/$path').readAsStringSync();
    final head = before.substring(0, before.indexOf('\n# Vision'));
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-editor')), findsNothing); // reading first
    await tester.tap(find.byKey(const ValueKey('segment-Edit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-editor')), findsOneWidget);

    await tester.enterText(field('doc-editor'), '\n# Vision\n\nSaved by typing.\n');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Editing…'), findsOneWidget);
    expect(File('$ws/$path').readAsStringSync(), before); // not yet: it waits for a pause
    await tester.pump(const Duration(milliseconds: 800));
    await settle(
      tester,
      () =>
          File('$ws/$path').readAsStringSync().contains('Saved by typing') && find.text('Saved').evaluate().isNotEmpty,
    );
    expect(File('$ws/$path').readAsStringSync(), '$head\n# Vision\n\nSaved by typing.\n');
    expect(find.text('Saved'), findsOneWidget);
    // It did not become an undo step or a toast: autosave is not an "edit" the user made.
    expect(c.canUndo, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('doc-editor')), findsNothing);
    expect(find.text('Saved by typing.'), findsOneWidget); // rendered
  });

  testWidgets('leaving the editor saves what is pending', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Orbit/Resources/Vision.md';
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('segment-Edit')));
    await tester.pumpAndSettle();
    await tester.enterText(field('doc-editor'), '\n# Vision\n\nQuick.\n');
    await tester.pump(const Duration(milliseconds: 50));
    nav.go(const WorkspaceTarget()); // away before the pause
    await tester.pumpAndSettle();
    await settle(tester, () => File('$ws/$path').readAsStringSync().endsWith('Quick.\n'));
    expect(File('$ws/$path').readAsStringSync(), endsWith('\n# Vision\n\nQuick.\n'));
  });

  testWidgets('a change made elsewhere is adopted when nothing is unsaved, and offered as a choice when there is', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Orbit/Resources/Vision.md';
    final file = File('$ws/$path');
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('segment-Edit')));
    await tester.pumpAndSettle();

    // Nothing unsaved: Obsidian's change simply shows up.
    file.writeAsStringSync('${file.readAsStringSync()}\nFrom Obsidian.\n');
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    expect((tester.widget(field('doc-editor')) as EditableText).controller.text, contains('From Obsidian.'));

    // Unsaved typing, then another change: nothing is overwritten until you choose.
    await tester.enterText(field('doc-editor'), '\n# Vision\n\nMine.\n');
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
    await settle(tester, () => file.readAsStringSync().endsWith('Mine.\n'));
    expect(file.readAsStringSync(), endsWith('\n# Vision\n\nMine.\n'));
    expect(find.byKey(const ValueKey('doc-external')), findsNothing);
  });

  testWidgets('Load theirs drops the unsaved text for the file on disk', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    const path = 'Orbit/Resources/Vision.md';
    final file = File('$ws/$path');
    nav.go(const DocTarget(path));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('segment-Edit')));
    await tester.pumpAndSettle();
    await tester.enterText(field('doc-editor'), 'mine');
    await tester.pump(const Duration(milliseconds: 50));
    file.writeAsStringSync('${file.readAsStringSync()}\nTheirs.\n');
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load theirs'));
    await tester.pumpAndSettle();
    expect((tester.widget(field('doc-editor')) as EditableText).controller.text, contains('Theirs.'));
    expect(find.byKey(const ValueKey('doc-external')), findsNothing);
  });

  testWidgets('a read-only workspace offers no Edit', (tester) async {
    final dir = Directory.systemTemp.createTempSync('tks_ro_').path;
    File('$dir/notes.md').writeAsStringSync('# Just notes\n');
    final (:c, :nav, :ws) = await boot(tester, workspace: dir);
    expect(c.workspace!.info.writable, isFalse);
    expect(find.byKey(const ValueKey('segment-Edit')), findsNothing);
  });

  testWidgets('? shows every shortcut and Esc closes it; the palette makes things too', (tester) async {
    await boot(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts')), findsOneWidget);
    expect(find.text('Go to its Resources'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts')), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('New team…'), findsOneWidget);
    expect(find.text('New project…'), findsOneWidget);
    expect(find.text('New document…'), findsOneWidget);
    await tester.tap(find.text('New team…'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-team')), findsOneWidget);
  });

  testWidgets('Cmd+N opens the New menu; arrows and Enter choose', (tester) async {
    await boot(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-menu')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // project
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-menu')), findsNothing);
    expect(find.byKey(const ValueKey('new-project')), findsOneWidget);
  });

  testWidgets('a team\'s "+" scopes the menu to it', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('sidebar-2')))); // Harbor's header
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('team-new-HAR')));
    await tester.pumpAndSettle();
    expect(find.text('In Harbor'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('new-project')));
    await tester.pumpAndSettle();
    expect(find.text('Harbor'), findsWidgets); // the dialog starts in that team
    await tester.enterText(field('project-title'), 'Billing');
    await tester.tap(find.text('Create project'));
    await settle(tester, () => c.workspace!.projects.containsKey('P-HAR-002'));
    expect(c.workspace!.projects.keys, contains('P-HAR-002'));
  });

  testWidgets('an empty workspace: Home asks for a team, and the first team can be made', (tester) async {
    final dir = Directory.systemTemp.createTempSync('tks_empty_').path;
    File('$dir/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Empty"\nformat: 1\n---\n\n# Empty\n');
    final (:c, :nav, :ws) = await boot(tester, workspace: dir);
    expect(find.textContaining('no teams yet'), findsOneWidget);
    // Without a team there is nothing to file issues under: asking says why and offers the way out.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('new-team')), findsOneWidget);
    await tester.enterText(field('team-name'), 'First');
    await tester.enterText(field('team-members'), 'Tyler');
    await tester.tap(find.text('Create team'));
    await settle(tester, () => c.workspace!.teams.containsKey('FIR'));
    expect(c.workspace!.teams['FIR']?.members, ['Tyler']);
    expect(nav.current, const TeamProjectsTarget('FIR'));
    await tester.pump(const Duration(seconds: 5)); // the "Created team" toast goes away
  });

  group('goldens', () {
    Future<void> golden(WidgetTester tester, String name) =>
        expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));

    testWidgets('projects, overview, resources, the New menu and the team dialog', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TeamProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      await golden(tester, 'projects_dark');

      nav.openProject('P-ORB-001');
      await tester.pumpAndSettle();
      await golden(tester, 'project_overview_dark');

      nav.setTab('P-ORB-001', ProjectTab.resources);
      await tester.pumpAndSettle();
      await golden(tester, 'project_resources_dark');

      nav.go(const TeamResourcesTarget('ORB'));
      await tester.pumpAndSettle();
      await golden(tester, 'team_resources_dark');

      nav.go(const DocTarget('Orbit/Resources/Vision.md'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('segment-Edit')));
      await tester.pumpAndSettle();
      await golden(tester, 'editor_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('sidebar-new')));
      await tester.pumpAndSettle();
      await golden(tester, 'new_menu_dark');
      await tester.tap(find.byKey(const ValueKey('new-team')));
      await tester.pumpAndSettle();
      await tester.enterText(field('team-name'), 'Nebula');
      await tester.pumpAndSettle();
      await golden(tester, 'new_team_dark');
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
