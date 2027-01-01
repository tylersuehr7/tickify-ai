import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The workspace's Issues (what "All Pods › Triage / Issues" became): its tile in the sidebar, the list over the
/// issues in no pod, the pods' own and the projects' ("Pod and project"), the Triage filter chip and the quick add.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(
    WidgetTester tester, {
    String? fixedName,
    void Function(String ws)? prepare,
  }) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: fixedName);
    prepare?.call(ws);
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps
      ..add(ws)
      ..add(support);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    await tester.runAsync(() async {
      await c.open(ws);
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

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder within(Finder of, Finder f) => find.descendant(of: of, matching: f);

  /// Waits (in real time, since writes are real) until [done], then the frames it causes.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50)); // the test clock too: a write may wait on a timer
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  /// Moves a Harbor issue into Triage, so Triage has issues of both pods (the fixture has only Orbit's).
  void harborTriage(String ws) {
    final f = File('$ws/Pods/HAR/Projects/P-HAR-001/Issues/HAR-001.md');
    f.writeAsStringSync(f.readAsStringSync().replaceFirst(RegExp(r'^status: .*$', multiLine: true), 'status: Triage'));
  }

  bool open(Issue i) => !const {'Done', 'Canceled'}.contains(i.status);

  /// The sidebar row that goes to [target].
  Finder rowTo(WorkspaceRepository c, NavTarget target) =>
      key('sidebar-${sidebarEntries(c.workspace!).indexWhere((e) => e.target == target)}');

  testWidgets('Issues is the second of the workspace\'s tiles, after Home and above Pods: a glyph, a badge for what '
      'is in Triage, and what it counts under the pointer', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    final sidebar = key('sidebar-list');
    final entries = sidebarEntries(c.workspace!);
    // Home, Issues, Library, Agents and Needs attention are tiles 0 to 4; there is no "All Pods" section.
    expect([for (final e in entries.take(5)) e.tile], everyElement(isTrue));
    expect([for (final e in entries.take(5)) e.label], ['Home', 'Issues', 'Library', 'Agents', 'Needs attention']);
    expect((entries[1].label, entries[1].target), ('Issues', const AllIssuesTarget()));
    expect(entries.skip(5).where((e) => e.tile), isEmpty);
    expect(find.text('All Pods'), findsNothing);
    final pods = within(sidebar, find.text('Pods'));
    expect(pods, findsOneWidget);
    // The tiles are one row of equal boxes, left to right, above "Pods".
    final tiles = [for (var k = 0; k < 5; k++) tester.getRect(key('sidebar-$k'))];
    for (var k = 1; k < 5; k++) {
      expect((tiles[k].top, tiles[k].height), (tiles[0].top, tiles[0].height), reason: 'tile $k');
      expect(tiles[k].width, closeTo(tiles[0].width, .01), reason: 'tile $k');
      expect(tiles[k].left, greaterThan(tiles[k - 1].right), reason: 'tile $k');
    }
    expect(tester.getRect(pods).top, greaterThan(tiles[4].bottom));
    // A tile is its glyph alone: no name in it.
    for (final name in ['Home', 'Needs attention', 'Agents', 'Library', 'Issues']) {
      expect(within(key('sidebar-tiles'), find.text(name)), findsNothing, reason: name);
    }
    expect(within(key('sidebar-1'), find.byType(CustomPaint)), findsWidgets);
    // The badge: how many of the listed issues are in Triage. What is open is said under the pointer.
    final issuesOf = c.workspace!.issues.values;
    final inTriage = issuesOf.where((i) => i.status == 'Triage').length;
    final openIssues = issuesOf.where(open).length;
    expect(inTriage, greaterThan(0));
    expect(within(key('tile-badge-Issues'), find.text('$inTriage')), findsOneWidget);
    expect(within(key('sidebar-1'), key('tile-badge-Issues')), findsOneWidget);
    expect(
      tester.widget<TTooltip>(within(key('sidebar-1'), find.byType(TTooltip))).message,
      'Issues · $openIssues open, $inTriage in Triage',
    );
    // A pod has no Triage row: its Issues row counts what is open, Triage included.
    expect(within(sidebar, find.text('Triage')), findsNothing);
    final orbOpen = issuesOf.where((i) => i.podKey == 'ORB' && open(i)).length;
    expect(issuesOf.where((i) => i.podKey == 'ORB' && i.inTriage), isNotEmpty);
    expect(within(rowTo(c, const PodIssuesTarget('ORB')), find.text('$orbOpen')), findsOneWidget);
    // The tile opens the workspace's Issues.
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
  });

  testWidgets('with one pod, or none, the Issues tile is still there: a workspace needs no pod to have issues', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester, prepare: (ws) => Directory('$ws/Pods/HAR').deleteSync(recursive: true));
    final sidebar = key('sidebar-list');
    expect(c.workspace!.pods.keys, ['ORB']);
    expect(within(sidebar, find.text('Pods')), findsOneWidget);
    expect(find.text('All Pods'), findsNothing);
    expect(within(sidebar, find.text('Triage')), findsNothing); // Triage is no row any more, not even the pod's own
    expect(within(sidebar, find.text('Issues')), findsOneWidget); // the pod's own
    expect(sidebarEntries(c.workspace!)[1].target, const AllIssuesTarget());
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    expect(key('row-ORB-001'), findsOneWidget);
    expect(key('group-place:ORB'), findsOneWidget);
    expect(key('group-place:HAR'), findsNothing);

    // No pod at all: the tile is there, and so is the list, ready for the first issue.
    nav.go(const WorkspaceTarget());
    Directory('$ws/Pods').deleteSync(recursive: true);
    await tester.runAsync(c.reload);
    await tester.pumpAndSettle();
    expect(c.workspace!.pods, isEmpty);
    expect(c.workspace!.info.writable, isTrue);
    expect(sidebarEntries(c.workspace!).map((e) => e.target), [
      const WorkspaceTarget(),
      const AllIssuesTarget(),
      const LibraryTarget(),
      const AgentsTarget(),
      const NeedsAttentionTarget(),
    ]);
    expect(key('tile-badge-Issues'), findsNothing); // nothing in Triage
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    expect(find.text('Workspace · 0 issues'), findsOneWidget);
    expect(key('issues-empty'), findsOneWidget);
    expect(key('issue-quick-add'), findsOneWidget);
    await tester.runAsync(() => c.search!.close()); // the reload's index sync, before teardown removes its folder
  });

  testWidgets('Issues: every pod\'s issues, Triage included, grouped by pod and project, each row with its pod\'s '
      'mark; a group folds', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    final issuesOf = c.workspace!.issues.values;
    final shown = issuesOf.where(open).length;
    expect(find.text('Workspace · $shown issues'), findsOneWidget);
    expect(find.text('Group: Pod and project'), findsOneWidget);
    expect(key('row-HAR-001'), findsOneWidget);
    expect(key('row-ORB-001'), findsOneWidget);
    expect(key('row-ORB-018'), findsOneWidget, reason: 'in Triage, and Triage is a status like the others');
    // No issue is in no pod, so there is no "Workspace" group. Harbor's group, then Orbit's: each headed by the
    // pod's mark, its name and the number of its issues; under it the pod's own, then each project's, set in.
    expect(key('group-place:$noPodKey'), findsNothing);
    final harbor = key('group-place:HAR'), orbit = key('group-place:ORB');
    final portal = key('group-place:HAR/P-HAR-001'), engine = key('group-place:ORB/P-ORB-001');
    double top(Finder f) => tester.getRect(f).top;
    expect(top(harbor), lessThan(top(portal)));
    expect(top(portal), lessThan(top(key('row-HAR-001'))));
    expect(top(orbit), greaterThan(top(key('row-HAR-001'))));
    expect(top(key('row-ORB-018')), inExclusiveRange(top(orbit), top(engine)), reason: 'the pod\'s own come first');
    expect(top(engine), lessThan(top(key('row-ORB-001'))));
    expect(within(harbor, find.text('Harbor')), findsOneWidget);
    expect(within(harbor, find.text('${issuesOf.where((i) => i.podKey == 'HAR' && open(i)).length}')), findsOneWidget);
    expect(tester.widget<PodMark>(within(orbit, find.byType(PodMark))).podKey, 'ORB');
    expect(within(orbit, find.text('${issuesOf.where((i) => i.podKey == 'ORB' && open(i)).length}')), findsOneWidget);
    expect(within(engine, find.text('P-ORB-001 Engine')), findsOneWidget);
    expect(
      within(engine, find.text('${issuesOf.where((i) => i.projectId == 'P-ORB-001' && open(i)).length}')),
      findsOneWidget,
    );
    expect(
      tester.getRect(within(engine, find.text('P-ORB-001 Engine'))).left,
      greaterThan(tester.getRect(within(orbit, find.text('Orbit'))).left),
      reason: 'a project is set in under its pod',
    );
    // A row's mark: its pod's, between the priority and the ID; the heading "ID" stays over the IDs.
    final mark = tester.widget<PodMark>(key('pod-mark-ORB-001'));
    expect((mark.podKey, mark.name), ('ORB', 'Orbit'));
    final id = tester.getRect(within(key('row-ORB-001'), find.text('ORB-001')));
    expect(tester.getRect(key('pod-mark-ORB-001')).right, lessThan(id.left));
    expect(tester.getRect(within(key('issue-columns'), find.text('ID'))).left, id.left);
    // The state filters are there, as in a pod's Issues, Triage first.
    expect(tester.getRect(key('filter-Triage')).right, lessThan(tester.getRect(key('filter-Ready')).left));

    // A click on a group's heading folds it away (a pod's with its projects'), and another opens it; the count of
    // issues is of the list, folded or not.
    await tester.tap(harbor);
    await tester.pumpAndSettle();
    expect(key('row-HAR-001'), findsNothing);
    expect(portal, findsNothing);
    expect(harbor, findsOneWidget);
    expect(key('row-ORB-001'), findsOneWidget);
    expect(find.text('Workspace · $shown issues'), findsOneWidget);
    expect(nav.memory.collapsedGroups['issues:*'], {'place:HAR'});
    await tester.tap(engine); // a project's: the pod's own issues stay
    await tester.pumpAndSettle();
    expect(key('row-ORB-001'), findsNothing);
    expect(key('row-ORB-018'), findsOneWidget);
    await tester.tap(harbor);
    await tester.tap(engine);
    await tester.pumpAndSettle();
    expect(key('row-HAR-001'), findsOneWidget);
    expect(key('row-ORB-001'), findsOneWidget);

    // A pod's own Issues has no marks and neither grouping by pod.
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    expect(key('pod-mark-ORB-001'), findsNothing);
    expect(find.text('Group: Status'), findsOneWidget);
    await tester.tap(key('group-by'));
    await tester.pumpAndSettle();
    expect(key('option-Status'), findsOneWidget);
    expect(key('option-Pod'), findsNothing);
    expect(key('option-Pod and project'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Back in the workspace's, the menu offers both.
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('group-by'));
    await tester.pumpAndSettle();
    expect(key('option-Pod'), findsOneWidget);
    expect(key('option-Pod and project'), findsOneWidget);
    await tester.tap(key('option-Status'));
    await tester.pumpAndSettle();
    expect(find.text('Group: Status'), findsOneWidget);
    expect(key('group-status:Triage'), findsOneWidget);
    expect(harbor, findsNothing);
    // The view remembers its grouping.
    nav.go(const WorkspaceTarget());
    await tester.pumpAndSettle();
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.text('Group: Status'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the Triage chip: every pod\'s Triage issues together, with how many; an issue opened from it comes '
      'back to it; with nothing in Triage it says Triage is clear', (tester) async {
    final (:c, :nav, :ws) = await boot(tester, prepare: harborTriage);
    expect(c.workspace!.issue('HAR-001')!.status, 'Triage');
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    // Off: everything, and the chip says how many are waiting to be sorted.
    final chip = key('filter-Triage');
    expect(within(chip, find.text('Triage')), findsOneWidget);
    expect(within(chip, find.text('2')), findsOneWidget);
    expect(key('row-ORB-001'), findsOneWidget);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget()); // a filter of the list, not a page
    expect(find.text('Workspace · 2 issues'), findsOneWidget);
    expect(key('row-HAR-001'), findsOneWidget);
    expect(key('row-ORB-018'), findsOneWidget);
    expect(key('row-ORB-001'), findsNothing);
    expect(key('pod-mark-HAR-001'), findsOneWidget);
    expect(within(chip, find.text('2')), findsOneWidget); // the count is of the view, whatever is filtered
    expect(key('filter-Ready'), findsOneWidget); // the other filters stay, to narrow further
    expect(key('issue-quick-add'), findsOneWidget); // and the quick add: an issue needs no pod
    await tester.tap(key('row-ORB-018'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-018'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    expect(key('row-ORB-001'), findsNothing, reason: 'the filter is still on');
    expect(key('row-ORB-018'), findsOneWidget);
    // Off again: everything is back.
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(key('row-ORB-001'), findsOneWidget);

    // Sorting the two empties Triage: the chip loses its number, and turned on it shows the scene.
    for (final id in ['HAR-001', 'ORB-018']) {
      await tester.runAsync(() => c.apply(SetProperty(id, 'status', 'Todo')));
    }
    await tester.pumpAndSettle();
    expect(c.workspace!.issues.values.where((i) => i.inTriage), isEmpty);
    expect(within(chip, find.text('2')), findsNothing);
    expect(within(chip, find.byType(Text)), findsOneWidget); // only its label
    expect(key('tile-badge-Issues'), findsNothing);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(key('triage-empty'), findsOneWidget);
    expect(find.text('Triage is clear'), findsOneWidget);
    expect(find.text('Workspace · 0 issues'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the quick add makes an issue in no pod: Issues/NOPOD-001.md, in Triage, under "Workspace"', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    final shown = c.workspace!.issues.values.where(open).length;
    final row = key('issue-quick-add');
    final input = within(row, find.byType(EditableText));
    expect(within(row, find.text('New issue')), findsOneWidget); // no "in <pod>": it is the workspace's
    expect(within(key('filter-Triage'), find.text('1')), findsOneWidget);
    await tester.tap(row);
    await tester.pump();
    await tester.enterText(input, 'Renew the signing certificate');
    await tester.pump();
    expect(find.text('to add'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Renew the signing certificate'));
    final made = c.workspace!.issue('NOPOD-001')!;
    expect(
      (made.podKey, made.projectId, made.status, made.title),
      (noPodKey, null, 'Triage', 'Renew the signing certificate'),
    );
    expect(made.path, 'Issues/NOPOD-001.md');
    expect(File('$ws/Issues/NOPOD-001.md').existsSync(), isTrue);
    expect(nav.selection.current, 'NOPOD-001');
    expect((tester.widget(input) as EditableText).controller.text, '');
    expect((tester.widget(input) as EditableText).focusNode.hasFocus, isTrue); // ready for the next
    // In the list: under "Workspace", the first group, above the pods'.
    final own = key('group-place:$noPodKey');
    expect(within(own, find.text('Workspace')), findsOneWidget);
    expect(within(own, find.byType(WorkspaceMark)), findsOneWidget);
    expect(tester.widget(key('pod-mark-NOPOD-001')), isA<WorkspaceMark>(), reason: 'its row has the workspace\'s mark');
    expect(tester.getRect(own).top, lessThan(tester.getRect(key('row-NOPOD-001')).top));
    expect(tester.getRect(key('row-NOPOD-001')).top, lessThan(tester.getRect(key('group-place:HAR')).top));
    expect(find.text('Workspace · ${shown + 1} issues'), findsOneWidget);
    // One more to sort: on the chip and on the tile's badge.
    expect(within(key('filter-Triage'), find.text('2')), findsOneWidget);
    expect(within(key('tile-badge-Issues'), find.text('2')), findsOneWidget);

    await tester.enterText(input, 'And the domain');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => c.workspace!.issue('NOPOD-002') != null);
    expect(c.workspace!.issue('NOPOD-002')!.title, 'And the domain');
    expect(c.workspace!.issues.values.where((i) => i.podKey == noPodKey), hasLength(2));
    // A pod's Issues does not list them; its quick add says whose issue it makes.
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    expect(key('row-NOPOD-001'), findsNothing);
    expect(within(key('issue-quick-add'), find.text('New issue in Orbit')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('New issue from the workspace\'s Issues starts in no pod, and makes one there', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TButton, 'New issue'));
    await tester.pumpAndSettle();
    expect(within(key('create'), find.text('New issue')), findsOneWidget);
    expect(within(key('create-pod'), find.text('No pod')), findsOneWidget);
    expect(within(key('create-project'), find.text('No project')), findsOneWidget);
    expect(within(key('create-milestone'), find.text('Milestone: none without a project')), findsOneWidget);
    // "No pod" is the first choice, and there is no "Any pod".
    await tester.tap(key('create-pod'));
    await tester.pumpAndSettle();
    final picker = key('picker');
    expect(within(picker, find.text('Any pod')), findsNothing);
    final names = [
      for (final name in ['No pod', 'Harbor', 'Orbit']) tester.getRect(within(picker, find.text(name))).top,
    ];
    expect(names, orderedEquals([...names]..sort()));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.enterText(key('create-title'), 'Across pods');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Across pods'));
    expect(find.textContaining('Choose a pod'), findsNothing);
    expect(key('create'), findsNothing);
    final made = c.workspace!.issues.values.singleWhere((i) => i.title == 'Across pods');
    expect((made.id, made.podKey, made.projectId, made.inTriage), ('NOPOD-001', noPodKey, null, true));
    expect(File('$ws/Issues/NOPOD-001.md').existsSync(), isTrue);
    expect(key('row-NOPOD-001'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the palette and G then I go to the workspace\'s Issues; Triage is no place to go to', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    Future<void> palette(String text) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, text);
      await tester.pumpAndSettle();
    }

    await palette('Issues');
    expect(find.textContaining('All pods'), findsNothing);
    await tester.tap(key('palette-item-issues-all'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    nav.go(const WorkspaceTarget());
    await tester.pumpAndSettle();

    // Triage finds the issue in it (and what else says so), but no "· Triage" place of a pod or of all pods.
    await palette('Triage');
    expect(find.textContaining('· Triage'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceTarget());

    // G then I, with no pod's row under the highlight: the workspace's Issues. G then T does nothing any more.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceTarget());
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('goldens: the workspace\'s Issues, and with its Triage filter on, with the sidebar\'s tiles', (
    tester,
  ) async {
    await boot(tester, fixedName: 'tks_golden_workspace_issues', prepare: harborTriage);
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    await golden('workspace_issues_dark');
    await tester.tap(key('filter-Triage'));
    await tester.pumpAndSettle();
    await golden('workspace_issues_triage_dark');
  });
}
