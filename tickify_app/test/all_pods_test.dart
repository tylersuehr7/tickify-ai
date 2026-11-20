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
import 'package:tickify_app/shell/shell.dart';

import 'support/fixture.dart';

/// "All Pods": the sidebar section over the pods, and its Triage and Issues views across every pod.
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

  /// Moves a Harbor issue into Triage, so Triage has issues of both pods (the fixture has only Orbit's).
  void harborTriage(String ws) {
    final f = File('$ws/Pods/HAR/Projects/P-HAR-001/Issues/HAR-001.md');
    f.writeAsStringSync(f.readAsStringSync().replaceFirst(RegExp(r'^status: .*$', multiLine: true), 'status: Triage'));
  }

  testWidgets('the section sits between the workspace rows and Pods, lined up with the rows above, with counts', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    final sidebar = key('sidebar-list');
    final all = within(sidebar, find.text('All Pods')), pods = within(sidebar, find.text('Pods'));
    expect(all, findsOneWidget);
    // Home, Needs attention, Agents, Library are rows 0 to 3; All Pods' Triage and Issues are 4 and 5.
    final library = tester.getRect(key('sidebar-3'));
    final triage = tester.getRect(key('sidebar-4')), issues = tester.getRect(key('sidebar-5'));
    expect(tester.getRect(all).top, greaterThan(library.bottom));
    expect(triage.top, greaterThan(tester.getRect(all).bottom));
    expect(tester.getRect(pods).top, greaterThan(issues.bottom));
    // The two labels look alike and start on the same column.
    expect(tester.getRect(all).left, tester.getRect(pods).left);
    expect(tester.widget<Text>(all).style, tester.widget<Text>(pods).style);
    // Rows as the workspace rows above: the same box, glyph column and text column.
    expect((triage.left, triage.right, triage.height), (library.left, library.right, library.height));
    Rect glyph(String row) => tester.getRect(within(key(row), find.byType(CustomPaint)).first);
    expect(glyph('sidebar-4').left, glyph('sidebar-3').left);
    expect(tester.getRect(within(key('sidebar-4'), find.text('Triage'))).left, tester.getRect(find.text('Home')).left);
    // Counts: Triage across pods, and open issues across pods.
    final issuesOf = c.workspace!.issues.values;
    final inTriage = issuesOf.where((i) => i.status == 'Triage').length;
    final open = issuesOf.where((i) => !const {'Triage', 'Done', 'Canceled'}.contains(i.status)).length;
    expect(within(key('sidebar-4'), find.text('$inTriage')), findsOneWidget);
    expect(within(key('sidebar-5'), find.text('$open')), findsOneWidget);
  });

  testWidgets('with one pod there is no All Pods section', (tester) async {
    await boot(tester, prepare: (ws) => Directory('$ws/Pods/HAR').deleteSync(recursive: true));
    final sidebar = key('sidebar-list');
    expect(within(sidebar, find.text('Pods')), findsOneWidget);
    expect(find.text('All Pods'), findsNothing);
    expect(within(sidebar, find.text('Triage')), findsOneWidget); // the pod's own
  });

  testWidgets('Issues: every pod\'s issues past Triage, grouped by pod, each row with its pod\'s mark', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    await tester.tap(key('sidebar-5'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllIssuesTarget());
    final shown = c.workspace!.issues.values
        .where((i) => !const {'Triage', 'Done', 'Canceled'}.contains(i.status))
        .length;
    expect(find.text('All pods · $shown issues'), findsOneWidget);
    expect(find.text('Group: Pod'), findsOneWidget);
    expect(key('row-HAR-001'), findsOneWidget);
    expect(key('row-ORB-001'), findsOneWidget);
    expect(key('row-ORB-018'), findsNothing, reason: 'in Triage');
    // Harbor's group, then Orbit's: each headed by the pod's mark and name.
    final harbor = tester.getRect(find.text('Harbor').last), orbit = tester.getRect(find.text('Orbit').last);
    expect(harbor.top, lessThan(tester.getRect(key('row-HAR-001')).top));
    expect(orbit.top, greaterThan(tester.getRect(key('row-HAR-001')).top));
    // A row's mark: its pod's, between the priority and the ID; the heading "ID" stays over the IDs.
    final mark = tester.widget<PodMark>(key('pod-mark-ORB-001'));
    expect((mark.podKey, mark.name), ('ORB', 'Orbit'));
    final id = tester.getRect(within(key('row-ORB-001'), find.text('ORB-001')));
    expect(tester.getRect(key('pod-mark-ORB-001')).right, lessThan(id.left));
    expect(tester.getRect(within(key('issue-columns'), find.text('ID'))).left, id.left);
    // The state filters are there, as in a pod's Issues.
    expect(key('filter-Ready'), findsOneWidget);
    // A pod's own Issues has no marks and no Pod grouping.
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    expect(key('pod-mark-ORB-001'), findsNothing);
    await tester.tap(key('group-by'));
    await tester.pumpAndSettle();
    expect(find.text('Pod'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Back in the view over all pods, the menu offers it.
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('group-by'));
    await tester.pumpAndSettle();
    expect(find.text('Pod'), findsOneWidget);
    await tester.tap(find.text('Status').first); // the menu's (the list has a Status column too)
    await tester.pumpAndSettle();
    expect(find.text('Group: Status'), findsOneWidget);
    // The view remembers its grouping.
    nav.go(const WorkspaceTarget());
    await tester.pumpAndSettle();
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.text('Group: Status'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Triage: every pod\'s Triage issues together; an issue opened from it lights its pod\'s row, and '
      'back returns', (tester) async {
    final (:c, :nav, :ws) = await boot(tester, prepare: harborTriage);
    expect(c.workspace!.issue('HAR-001')!.status, 'Triage');
    await tester.tap(key('sidebar-4'));
    await tester.pumpAndSettle();
    expect(nav.current, const AllTriageTarget());
    expect(find.text('All pods · 2 issues'), findsOneWidget);
    expect(key('row-HAR-001'), findsOneWidget);
    expect(key('row-ORB-018'), findsOneWidget);
    expect(key('row-ORB-001'), findsNothing);
    expect(key('pod-mark-HAR-001'), findsOneWidget);
    expect(key('filter-Ready'), findsNothing); // Triage is a filter already
    expect(find.byType(EditableText), findsNothing); // no quick add: it would need a pod
    await tester.tap(key('row-ORB-018'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-018'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(nav.current, const AllTriageTarget());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('New issue from a view over all pods starts with no pod chosen, and says to choose one', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    await tester.tap(find.text('New issue'));
    await tester.pumpAndSettle();
    expect(within(key('create-pod'), find.text('Any pod')), findsOneWidget);
    expect(within(key('create-project'), find.text('No project (Triage)')), findsOneWidget);
    await tester.enterText(key('create-title'), 'Across pods');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Choose a pod, or a project (which belongs to one)'), findsOneWidget);
    expect(c.workspace!.issues.values.where((i) => i.title == 'Across pods'), isEmpty);
  });

  testWidgets('the palette goes to both views', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    for (final (text, target) in [
      ('All pods · Triage', const AllTriageTarget()),
      ('All pods · Issues', const AllIssuesTarget()),
    ]) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, text);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(nav.current, target, reason: text);
    }
  });

  testWidgets('goldens: Issues and Triage over all pods, with the sidebar\'s section', (tester) async {
    await boot(tester, fixedName: 'tks_golden_all_pods', prepare: harborTriage);
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    await tester.tap(key('sidebar-5'));
    await tester.pumpAndSettle();
    await golden('all_pods_issues_dark');
    await tester.tap(key('sidebar-4'));
    await tester.pumpAndSettle();
    await golden('all_pods_triage_dark');
  });
}
