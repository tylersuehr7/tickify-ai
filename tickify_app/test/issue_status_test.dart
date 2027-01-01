import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';

import 'support/fixture.dart';

/// Status as a column of the issue list and the issue page's side panel: values that change are buttons, waiting
/// on is Human or nothing, Created and Updated show a time when the note has one.
void main() {
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path)..userName = 'Tyler';
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  const orb = 'Pods/ORB/Projects/P-ORB-001/Issues';
  String file(String id) => File('$ws/$orb/$id.md').readAsStringSync();
  Finder key(String k) => find.byKey(ValueKey(k));

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at, {Size size = const Size(1400, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => c.open(ws));
    final nav = Nav()..go(at);
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  /// Waits for [done] (a write is real file I/O), then lets the page follow.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened (${c.notice.value?.text})');
  }

  /// Chooses [item] in the open picker and waits for [written] in ORB-007's file.
  Future<void> pick(WidgetTester tester, String item, String written, {String id = 'ORB-007'}) async {
    expect(key('picker'), findsOneWidget);
    await tester.tap(key('pick-$item'));
    await tester.pump();
    final before = c.workspace;
    await until(tester, () => file(id).contains(written) && !identical(c.workspace, before));
    await tester.pump(const Duration(seconds: 5)); // the notice that says what changed goes away
    await tester.pumpAndSettle();
  }

  testWidgets('the list has a Status column: its button changes the status in the file, and does not select or '
      'open the issue', (tester) async {
    // Tall: the pod's Issues lists its Triage issue too, and ORB-007's row must stay on screen once it is In Progress.
    final nav = await pumpShell(tester, const ProjectTarget('P-ORB-001'), size: const Size(1400, 1100));
    nav.memory.pageTabs['project:P-ORB-001'] = 'Issues';
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    final heads = key('issue-columns');
    expect(find.descendant(of: heads, matching: find.text('Status')), findsOneWidget);
    final button = key('status-ORB-007');
    expect(find.descendant(of: button, matching: find.text('Todo')), findsOneWidget);
    expect(find.descendant(of: button, matching: find.byType(StatusIcon)), findsOneWidget);
    // The row itself no longer carries a status glyph: the only one is the button's.
    expect(find.descendant(of: key('row-ORB-007'), matching: find.byType(StatusIcon)), findsOneWidget);
    // The heading sits over the button's glyph.
    final glyph = find.descendant(of: button, matching: find.byType(StatusIcon));
    final head = find.descendant(of: heads, matching: find.text('Status'));
    expect(tester.getTopLeft(head).dx, tester.getTopLeft(glyph).dx);

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(nav.selection.current, isNot('ORB-007'), reason: 'the row is not selected');
    expect(nav.current, isA<PodIssuesTarget>(), reason: 'the issue is not opened');
    await pick(tester, 'In Progress', 'status: In Progress');
    expect(c.workspace!.issue('ORB-007')!.status, 'In Progress');
    expect(nav.current, isA<PodIssuesTarget>());
    expect(find.descendant(of: key('status-ORB-007'), matching: find.text('In Progress')), findsOneWidget);

    // A double click on the button is two clicks on it, not "open the issue".
    await tester.tap(key('status-ORB-007'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(tester.getCenter(key('status-ORB-007')));
    await tester.pumpAndSettle();
    expect(nav.current, isA<PodIssuesTarget>());
  });

  testWidgets('a click elsewhere on a row still selects it, in the Status column\'s empty space too', (tester) async {
    final nav = await pumpShell(tester, const PodIssuesTarget('ORB'));
    final row = tester.getRect(key('row-ORB-007'));
    final button = tester.getRect(key('status-ORB-007'));
    await tester.tapAt(Offset(button.left - 6, row.center.dy)); // the column's inset, left of the button
    await tester.pumpAndSettle();
    expect(nav.selection.current, 'ORB-007');
    await tester.tap(key('row-ORB-005'));
    await tester.pumpAndSettle();
    expect(nav.selection.current, 'ORB-005');
  });

  testWidgets('what waits on a person says Human, and the filter keeps every waiting issue', (tester) async {
    // Wide: the filters (Triage is one of them now) fit without scrolling sideways.
    await pumpShell(tester, const PodIssuesTarget('ORB'), size: const Size(1600, 900));
    expect(find.descendant(of: key('row-ORB-005'), matching: find.text('Human')), findsOneWidget);
    expect(key('waiting-ORB-005'), findsOneWidget);
    expect(key('waiting-ORB-007'), findsNothing);
    expect(find.text('Waiting on me'), findsNothing);
    await tester.tap(key('filter-Waiting on Human'));
    await tester.pumpAndSettle();
    expect(tester.widget<TFilterChip>(key('filter-Waiting on Human')).active, isTrue);
    expect(key('row-ORB-005'), findsOneWidget);
    expect(key('row-ORB-017'), findsOneWidget);
    expect(key('row-ORB-007'), findsNothing);
  });

  testWidgets('a narrow list keeps Status and lets labels, then Criteria, then Milestone go', (tester) async {
    await pumpShell(tester, const PodIssuesTarget('ORB'), size: const Size(820, 700));
    final heads = key('issue-columns');
    expect(tester.getSize(heads).width, lessThan(620));
    expect(find.descendant(of: heads, matching: find.text('Status')), findsOneWidget);
    expect(find.descendant(of: heads, matching: find.text('Criteria')), findsNothing);
    expect(key('status-ORB-007'), findsOneWidget);
    expect(find.descendant(of: key('row-ORB-007'), matching: find.byType(TChip)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a read-only workspace shows the status, in the list and the side panel, but not as a button', (
    tester,
  ) async {
    final readme = File('$ws/README.md');
    readme.writeAsStringSync(readme.readAsStringSync().replaceFirst(RegExp(r'format: \d+'), 'format: 3'));
    final nav = await pumpShell(tester, const PodIssuesTarget('ORB'));
    expect(c.workspace!.info.writable, isFalse);
    expect(tester.widget<StatusButton>(key('status-ORB-007')).onTap, isNull);
    await tester.tap(key('status-ORB-007'));
    await tester.pumpAndSettle();
    expect(key('picker'), findsNothing);
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    expect(tester.widget<StatusButton>(key('edit-status')).onTap, isNull);
    for (final k in ['priority', 'move', 'milestone', 'labels', 'parent', 'blocked_by', 'waiting_on']) {
      expect(tester.widget<PropertyButton>(key('edit-$k')).onTap, isNull, reason: k);
    }
    await tester.tap(key('edit-waiting_on'));
    await tester.pumpAndSettle();
    expect(key('picker'), findsNothing);
  });

  testWidgets('the side panel: every value that changes is a button that opens its picker', (tester) async {
    await pumpShell(tester, const IssueTarget('ORB-007'));
    final panel = key('issue-properties');
    expect(find.descendant(of: panel, matching: key('edit-status')), findsOneWidget);
    expect(tester.widget(key('edit-status')), isA<StatusButton>());
    for (final k in ['priority', 'move', 'milestone', 'labels', 'parent', 'blocked_by', 'waiting_on', 'estimate']) {
      expect(
        find.descendant(of: panel, matching: key('edit-$k')),
        findsOneWidget,
        reason: k,
      );
      expect(tester.widget<PropertyButton>(key('edit-$k')).onTap, isNotNull, reason: k);
    }
    // Names in one column, values in the other.
    final names = [
      for (final n in ['Status', 'Priority', 'Milestone', 'Waiting on', 'Created']) find.text(n),
    ];
    expect({for (final n in names) tester.getTopLeft(n).dx}, hasLength(1));
    final status = find.descendant(of: key('edit-status'), matching: find.byType(StatusIcon));
    final priority = find.descendant(of: key('edit-priority'), matching: find.byType(PriorityIcon));
    expect(tester.getTopLeft(status).dx, tester.getTopLeft(priority).dx);
    expect(tester.getTopLeft(find.byKey(const ValueKey('issue-created'))).dx, tester.getTopLeft(status).dx);
    // Nothing set reads as a quiet prompt.
    expect(tester.widget<PropertyButton>(key('edit-waiting_on')).empty, isTrue);
    expect(find.descendant(of: key('edit-waiting_on'), matching: find.text('None')), findsOneWidget);

    await tester.tap(key('edit-status'));
    await tester.pumpAndSettle();
    await pick(tester, 'In Review', 'status: In Review');
    await tester.tap(key('edit-priority'));
    await tester.pumpAndSettle();
    await pick(tester, '1', 'priority: 1');
    expect(find.descendant(of: key('edit-priority'), matching: find.text('Urgent')), findsOneWidget);
  });

  testWidgets('waiting on is Human or nothing: the button (and W) offer the two, and the file says which', (
    tester,
  ) async {
    await pumpShell(tester, const IssueTarget('ORB-007'));
    expect(file('ORB-007'), contains('waiting_on: []'));
    await tester.tap(key('edit-waiting_on'));
    await tester.pumpAndSettle();
    // Two choices, no names of people.
    expect(key('pick-none'), findsOneWidget);
    expect(key('pick-Human'), findsOneWidget);
    for (final person in ['Tyler', 'Sam', 'claude']) {
      expect(key('pick-$person'), findsNothing, reason: person);
    }
    await pick(tester, 'Human', 'waiting_on:\n  - Human\n');
    expect(find.descendant(of: key('edit-waiting_on'), matching: find.text('Human')), findsOneWidget);
    expect(find.descendant(of: key('edit-waiting_on'), matching: find.byType(PersonIcon)), findsOneWidget);
    expect(key('picker'), findsNothing, reason: 'one choice closes it');

    await tester.tap(key('edit-waiting_on'));
    await tester.pumpAndSettle();
    await pick(tester, 'none', 'waiting_on: []');
    expect(find.descendant(of: key('edit-waiting_on'), matching: find.text('None')), findsOneWidget);
  });

  testWidgets('Created and Updated show the time when the note has one, the date alone when it does not', (
    tester,
  ) async {
    final path = '$ws/$orb/ORB-007.md';
    File(path)
        .writeAsStringSync(file('ORB-007').replaceFirst(RegExp(r'updated: .*'), 'updated: 2026-11-19T14:32:05-05:00'));
    await pumpShell(tester, const IssueTarget('ORB-007'));
    expect(tester.widget<Text>(key('issue-created')).data, 'Nov 4, 2026');
    expect(tester.widget<Text>(key('issue-updated')).data, 'Nov 19, 2026, 14:32');
  });

  testWidgets('goldens: the list with its Status column, the issue page\'s side panel', (tester) async {
    final nav = await pumpShell(tester, const PodIssuesTarget('ORB'));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/issues_status_column_dark.png'));
    File('$ws/$orb/ORB-005.md')
        .writeAsStringSync(file('ORB-005').replaceFirst(RegExp(r'updated: .*'), 'updated: 2026-11-19T14:32:05-05:00'));
    await tester.runAsync(() => c.open(ws));
    nav.go(const IssueTarget('ORB-005'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/issue_side_panel_dark.png'));
  });
}
