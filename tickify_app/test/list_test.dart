import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

final now = DateTime.parse('2026-11-10T12:00:00-05:00'); // EXPECTED-vault-v2.md's NOW

List<String> render(List<ListRow> rows) => [
  for (final r in rows)
    switch (r) {
      GroupRow(:final label, :final count) => '# $label ($count)',
      IssueRow(:final issue) => issue.id,
    },
];

void main() {
  late String ws, support;
  late WorkspaceRepository c;
  setUp(() async {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
    c = WorkspaceRepository(supportDir: support);
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  group('listRows', () {
    late Workspace w;
    setUp(() async => w = await loadWorkspace(LocalFs(ws)));
    test('status groups in workflow order, issues in work order', () {
      expect(render(listRows(w, const IssueQuery(project: 'P-ORB-001', milestone: 'M0'), now)), [
        '# Backlog (1)',
        'ORB-008',
        '# Todo (4)',
        'ORB-004',
        'ORB-005',
        'ORB-006',
        'ORB-007',
        '# In Progress (1)',
        'ORB-001',
        '# In Review (1)',
        'ORB-003',
        '# Done (1)',
        'ORB-002',
        '# Canceled (1)',
        'ORB-009',
      ]);
    });
    test('priority groups: Urgent first, None last', () {
      // Triage is a status, and a filter: only ORB-018 is in it. ORB-019 (no project, Todo, no priority) is not.
      expect(render(listRows(w, const IssueQuery(pod: 'ORB', triage: true, groupBy: GroupBy.priority), now)), [
        '# Urgent (1)',
        'ORB-018',
      ]);
      final pod = render(listRows(w, const IssueQuery(pod: 'ORB', groupBy: GroupBy.priority), now));
      expect(pod.first, startsWith('# Urgent ('));
      expect(pod.sublist(pod.lastIndexWhere((r) => r.startsWith('#'))), ['# None (1)', 'ORB-019']);
    });
    test('label groups list an issue under each of its labels', () {
      final rows = render(listRows(w, const IssueQuery(project: 'P-HAR-001', groupBy: GroupBy.label), now));
      expect(rows.sublist(0, 2), ['# backend (6)', 'HAR-003']);
      expect(rows.where((r) => r == 'HAR-003').length, 2); // frontend and backend
      expect(rows.last, isNot('# No label (0)'));
    });
    test('filters at NOW match EXPECTED-vault-v2.md', () {
      List<String> ids(IssueQuery q) => [
        for (final r in listRows(w, q, now))
          if (r is IssueRow) r.issue.id,
      ];
      const p = IssueQuery(project: 'P-ORB-001', groupBy: GroupBy.none);
      expect(ids(p.copyWith(ready: true)), ['ORB-007', 'ORB-011', 'ORB-013']);
      expect(ids(p.copyWith(blocked: true)), ['ORB-006', 'ORB-010', 'ORB-012']); // ORB-010 (epic) waits on ORB-001
      expect(ids(p.copyWith(claimed: true)), ['ORB-004']);
      expect(ids(p.copyWith(waiting: true)), ['ORB-005']);
      expect(ids(p.copyWith(text: 'WRITER')), ['ORB-010', 'ORB-011', 'ORB-012']); // ORB-010 is titled Writers
    });
  });

  Future<Nav> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() => c.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    return nav;
  }

  testWidgets('J/K move the selection in the list, Enter opens the issue', (tester) async {
    final nav = await pumpShell(tester);
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    nav.go(const MilestoneTarget('P-ORB-001', 'M0'));
    await tester.pumpAndSettle();
    expect(find.text('Lint'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pump();
    expect(nav.selection.current, 'ORB-004');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    expect(nav.selection.current, 'ORB-008');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const IssueTarget('ORB-008'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M0'));
  });

  testWidgets('a reload from an external edit keeps the selection and the scroll position', (tester) async {
    // 120 extra issues so the list scrolls.
    final dir = '$ws/Pods/ORB/Projects/P-ORB-001/Issues';
    final template = File('$dir/ORB-007.md').readAsStringSync();
    for (var n = 100; n < 220; n++) {
      File('$dir/ORB-$n.md').writeAsStringSync(
        template
            .replaceAll('ORB-007', 'ORB-$n')
            .replaceAll('Lint', 'Extra $n')
            .replaceFirst('blocked_by:\n  - "[[ORB-003]]"\n  - "[[ORB-002]]"', 'blocked_by: []'),
      );
    }
    final nav = await pumpShell(tester);
    nav.go(const ProjectTarget('P-ORB-001'));
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable).last);
    scrollable.position.jumpTo(1500);
    nav.selection.select('ORB-150');
    await tester.pump();
    // An agent changes another issue on disk; the snapshot is replaced.
    final lint = File('$dir/ORB-007.md');
    lint.writeAsStringSync(lint.readAsStringSync().replaceFirst('status: Todo', 'status: In Review'));
    final fresh = await tester.runAsync(() => loadWorkspace(LocalFs(ws)));
    c.replace(fresh!);
    await tester.pump();
    expect(c.workspace!.issue('ORB-007')!.status, 'In Review');
    expect(nav.selection.current, 'ORB-150');
    expect(tester.state<ScrollableState>(find.byType(Scrollable).last).position.pixels, 1500);
    // replace() scheduled a lint run on a fake timer; unmount, then dispose to cancel it.
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
