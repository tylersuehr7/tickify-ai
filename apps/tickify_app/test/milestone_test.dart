import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/markdown/note_body.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/documents/embeds.dart';
import 'package:tickify_app/issues/issue_list.dart';
import 'package:tickify_app/projects/project_rules.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

void main() {
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path);
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  test('progress counts Done and In Review against the total, leaving Canceled out', () async {
    final w = await loadWorkspace(LocalFs(ws));
    final p = milestoneProgress(w, w.project('P-ORB-001')!, 'M0');
    expect((p.done, p.inReview, p.total, p.left), (1, 1, 8, 1)); // ORB-002 Done, ORB-003 In Review, ORB-009 Canceled
  });

  test('board embed targets: full path, suffix, project-wide view, not a board', () async {
    final w = await loadWorkspace(LocalFs(ws));
    String? show(String t, {String? from}) {
      final r = boardEmbedTarget(w, t, fromPath: from);
      return r == null ? null : '${r.project.id} ${r.milestone}';
    }

    expect(show('Orbit/Projects/P-ORB-001 Engine/Board.base#M1'), 'P-ORB-001 M1');
    expect(show('P-ORB-001 Engine/Board.base#M0'), 'P-ORB-001 M0');
    expect(show('Orbit/Projects/P-ORB-001 Engine/Board.base#Everything'), 'P-ORB-001 null');
    expect(show('ORB-001 Foundations'), isNull);
    // A bare `Board.base` matches every project with a board: the embedding note's project decides.
    expect(show('Board.base#M1', from: 'Orbit/Projects/P-ORB-001 Engine/Issues/ORB-008 Lint.md'), 'P-ORB-001 M1');
    expect(show('Board.base#M1'), isNull);
  });

  test('a milestone body leaves out the frontmatter, H1 and Project line', () async {
    final w = await loadWorkspace(LocalFs(ws));
    final body = noteBody(w.project('P-ORB-001')!.milestones['M0']!.note);
    expect(body, startsWith('## Goal\n'));
    expect(body, isNot(contains('**Project:**')));
  });

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at) async {
    tester.view.physicalSize = const Size(1400, 1000);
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

  testWidgets('the milestone overview: goal, exit criteria, progress, the issues embed in work order, Summary', (
    tester,
  ) async {
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M0'));
    final overview = find.byKey(const ValueKey('milestone-overview'));
    expect(find.descendant(of: overview, matching: find.text('The foundations milestone of Engine.')), findsOneWidget);
    expect(
      find.descendant(of: overview, matching: find.text('Every issue in the milestone is In Review or Done.')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: overview, matching: find.text('Written when the milestone reaches In Review.')),
      findsOneWidget,
    ); // Summary
    expect(find.textContaining('25% · 1 Done · 1 In Review · of 8 (1 canceled not counted)'), findsOneWidget);
    final embed = find.byKey(const ValueKey('embed-P-ORB-001-M0'));
    expect(embed, findsOneWidget);
    final ids = [
      for (final e in find.descendant(of: embed, matching: find.textContaining(RegExp(r'^ORB-\d+$'))).evaluate())
        (e.widget as Text).data!,
    ];
    expect(ids, ['ORB-001', 'ORB-002', 'ORB-003', 'ORB-004', 'ORB-005', 'ORB-006', 'ORB-007', 'ORB-008', 'ORB-009']);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/milestone_dark.png'));

    // The Issues tab is the filterable list, and the choice sticks for this milestone.
    await tester.tap(find.byKey(const ValueKey('tab-Issues')));
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget);
    nav.go(const IssueTarget('ORB-001'));
    await tester.pumpAndSettle();
    nav.back();
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsOneWidget);
  });

  testWidgets('a board embed in an issue body renders as the milestone list; Open goes to the milestone', (
    tester,
  ) async {
    final f = Directory(ws).listSync(recursive: true).whereType<File>().firstWhere((f) => f.path.contains('ORB-008 '));
    f.writeAsStringSync(
      f.readAsStringSync().replaceFirst(
        '## Log',
        'See ![[Orbit/Projects/P-ORB-001 Engine/Board.base#M1]] for the next step.\n\n## Log',
      ),
    );
    final nav = await pumpShell(tester, const IssueTarget('ORB-008'));
    final embed = find.byKey(const ValueKey('embed-P-ORB-001-M1'));
    expect(embed, findsOneWidget);
    expect(find.descendant(of: embed, matching: find.text('ORB-011')), findsOneWidget);
    expect(find.text('See '), findsOneWidget); // text around the embed is kept, as its own paragraphs
    expect(find.textContaining('for the next step.'), findsOneWidget);
    await tester.tap(find.descendant(of: embed, matching: find.text('Open')));
    await tester.pumpAndSettle();
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M1'));
  });
}
