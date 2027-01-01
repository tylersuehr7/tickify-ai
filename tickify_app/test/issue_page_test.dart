import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/markdown/note_body.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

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

  test('the body leaves out the frontmatter, H1, header line and Log', () async {
    final w = await loadWorkspace(LocalFs(ws));
    final body = noteBody(w.issue('ORB-010')!.note);
    expect(body, startsWith('## Goal\nDeliver writers.'));
    expect(body, contains('## Issues\n1. [[ORB-011]]'));
    for (final gone in ['id: ORB-010', '# ORB-010 Writers', '**Milestone:**', '## Log', 'created.']) {
      expect(body, isNot(contains(gone)), reason: gone);
    }
  });

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at, {Size size = const Size(1400, 900)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() => c.open(ws));
    final nav = Nav()..go(at);
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  testWidgets('the issue page: body, properties, sub-issues, relations both ways, Activity', (tester) async {
    final nav = await pumpShell(tester, const IssueTarget('ORB-010'));
    expect(find.text('Deliver writers.'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('issue-properties')), matching: find.text('M1 Writers')),
      findsOneWidget,
    );
    for (final id in ['ORB-011', 'ORB-012', 'ORB-013']) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('relations-Sub-issues')),
          matching: find.byKey(ValueKey('open-$id')),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('relations-Blocked by')),
        matching: find.byKey(const ValueKey('open-ORB-001')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const ValueKey('activity')), matching: find.text('Nov 1, 2026')),
      findsOneWidget,
    );
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/issue_dark.png'));

    // A wikilink in the body opens the issue it resolves to.
    await tester.tap(find.byKey(const ValueKey('link-ORB-012')));
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-012'));

    // The other direction: ORB-001 blocks ORB-010.
    nav.go(const IssueTarget('ORB-001'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('relations-Blocks')),
        matching: find.byKey(const ValueKey('open-ORB-010')),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('open-ORB-010')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-ORB-010')));
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-010'));
  });

  testWidgets('Activity marks agents and sessions', (tester) async {
    await pumpShell(tester, const IssueTarget('ORB-003'));
    final activity = find.byKey(const ValueKey('activity'));
    expect(find.descendant(of: activity, matching: find.text('⚙ agent')), findsOneWidget);
    expect(find.descendant(of: activity, matching: find.text('session orb-m0-2')), findsOneWidget);
    expect(find.descendant(of: activity, matching: find.text('Human')), findsOneWidget); // no author: a person
    expect(find.descendant(of: activity, matching: find.text('Tyler')), findsNothing); // never by name
  });

  testWidgets('Space peeks the selected issue beside the list; J follows; Esc closes', (tester) async {
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M0'), size: const Size(1600, 900));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    final peek = find.byKey(const ValueKey('peek'));
    expect(peek, findsOneWidget);
    expect(find.descendant(of: peek, matching: find.text('ORB-008')), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/peek_dark.png'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.pumpAndSettle();
    expect(find.descendant(of: peek, matching: find.text('ORB-004')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(peek, findsNothing);
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M0')); // Esc closed the peek, it didn't go back
  });

  testWidgets('typing in a field on a list (the quick add) is not taken as shortcuts; Esc leaves it', (tester) async {
    final nav = await pumpShell(tester, const PodIssuesTarget('ORB'));
    final field = find.descendant(
      of: find.byKey(const ValueKey('issue-quick-add')),
      matching: find.byType(EditableText),
    );
    await tester.tap(field);
    await tester.pump(kDoubleTapTimeout);
    for (final k in [LogicalKeyboardKey.keyJ, LogicalKeyboardKey.space, LogicalKeyboardKey.keyK]) {
      expect(await tester.sendKeyEvent(k), isFalse, reason: '$k');
    }
    expect(nav.selection.current, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    // The list has the keys again: J is on its first row, the pod's issue in Triage (the first group).
    expect(nav.selection.current, 'ORB-018');
    expect(c.workspace!.issue(nav.selection.current ?? '')?.inTriage, isTrue);
  });
}
