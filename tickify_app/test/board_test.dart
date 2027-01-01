import 'dart:io';

import 'package:flutter/gestures.dart';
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

void main() {
  late String ws;
  setUp(() => ws = copyFixture());
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  final now = DateTime.parse('2026-11-10T12:00:00-05:00');

  test('columns follow the pod statuses; an unknown status gets its own column', () async {
    var w = await loadWorkspace(LocalFs(ws));
    String render(List<BoardColumn> cols) =>
        cols.map((c) => '${c.status}${c.known ? '' : '?'}: ${c.issues.map((i) => i.id).join(' ')}').join(' | ');
    expect(
      render(boardColumns(w, const IssueQuery(project: 'P-ORB-001', milestone: 'M0'), now)),
      'Triage:  | Backlog: ORB-008 | Todo: ORB-004 ORB-005 ORB-006 ORB-007 | In Progress: ORB-001 | In Review: ORB-003 | Done: ORB-002 | Canceled: ORB-009',
    );
    final path = w.issue('ORB-007')!.path;
    w = w.withText(path, w.notes[path]!.text.replaceFirst('status: Todo', 'status: Doing'));
    final cols = boardColumns(w, const IssueQuery(project: 'P-ORB-001', milestone: 'M0'), now);
    expect(render(cols).split(' | ').last, 'Doing?: ORB-007');
  });

  testWidgets('the List/Board toggle shows the board, with cards by status', (tester) async {
    tester.view.physicalSize = const Size(2600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final support = Directory.systemTemp.createTempSync('tks_app_support_');
    addTearDown(() => support.deleteSync(recursive: true));
    final c = WorkspaceRepository(supportDir: support.path);
    // ORB-008 gets a status outside Orbit's list, so the board shows an extra column.
    final f = Directory(ws)
        .listSync(recursive: true)
        .whereType<File>()
        .firstWhere((f) => f.path.endsWith('/ORB-008.md'));
    f.writeAsStringSync(f.readAsStringSync().replaceFirst('status: Backlog', 'status: Doing'));
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() => c.open(ws));
    final nav = Nav()..go(const MilestoneTarget('P-ORB-001', 'M0'));
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('column-Todo')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-ORB-007')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('column-Doing')), matching: find.text('lint: status-unknown')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('column-Doing')),
        matching: find.byKey(const ValueKey('card-ORB-008')),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('card-ORB-007')));
    expect(nav.selection.current, 'ORB-007');
    await tester.pump(kDoubleTapTimeout);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/board_dark.png'));
  });
}
