import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/edit_results.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'picker_test.dart' show Recorder, filesOf;
import 'support/fixture.dart';

final fixed = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });
  String temp(String Function() make) {
    final t = make();
    temps.add(t);
    return t;
  }

  String support() => temp(() => Directory.systemTemp.createTempSync('tks_support_').path);

  Future<(Recorder, Nav)> pumpList(WidgetTester tester, {Size size = const Size(1600, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = Recorder(support());
    await tester.runAsync(() => rec.open(temp(copyFixture)));
    final nav = Nav()..go(const MilestoneTarget('P-ORB-001', 'M0'));
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.runAsync(() async => rec.search?.close()));
    return (rec, nav);
  }

  Future<void> keys(WidgetTester tester, List<LogicalKeyboardKey> ks, {LogicalKeyboardKey? hold}) async {
    if (hold != null) await tester.sendKeyDownEvent(hold);
    for (final k in ks) {
      await tester.sendKeyEvent(k);
    }
    if (hold != null) await tester.sendKeyUpEvent(hold);
    await tester.pumpAndSettle();
  }

  Future<void> shiftTap(WidgetTester tester, Finder f) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(f);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  const j = LogicalKeyboardKey.keyJ, x = LogicalKeyboardKey.keyX;

  testWidgets('X, Shift+X, Shift+click and Cmd+A select in the list and the board; Esc clears', (tester) async {
    final (rec, nav) = await pumpList(tester, size: const Size(2600, 1000));
    // M0 in work order: ORB-008 (Backlog), ORB-004…007 (Todo), ORB-001, ORB-003, ORB-002, ORB-009.
    await keys(tester, [j, x]);
    expect(nav.selection.marked, {'ORB-008'});
    await keys(tester, [j, j]);
    await keys(tester, [x], hold: LogicalKeyboardKey.shiftLeft);
    expect(nav.selection.marked, {'ORB-008', 'ORB-004', 'ORB-005'});
    expect(find.text('3 selected'), findsOneWidget);
    await keys(tester, [LogicalKeyboardKey.escape]);
    expect(nav.selection.marked, isEmpty);
    await keys(tester, [x]); // toggles ORB-005 (the cursor) and anchors there
    await shiftTap(tester, find.byKey(const ValueKey('row-ORB-001')));
    expect(nav.selection.marked, {'ORB-005', 'ORB-006', 'ORB-007', 'ORB-001'});
    await keys(tester, [LogicalKeyboardKey.keyA], hold: LogicalKeyboardKey.metaLeft);
    // Every issue the list shows (it leaves out Done and Canceled until asked).
    final shown = rec.workspace!.issues.values.where(
      (i) => i.projectId == 'P-ORB-001' && i.milestone == 'M0' && !closedStatuses.contains(i.status),
    );
    expect(nav.selection.marked, hasLength(shown.length));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/bulk_dark.png'));
    await keys(tester, [LogicalKeyboardKey.escape]);
    // The board: X on the cursor, Shift+click on a card.
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await keys(tester, [x]);
    await shiftTap(tester, find.byKey(const ValueKey('card-ORB-007')));
    expect(nav.selection.marked, {'ORB-001', 'ORB-007'}); // the Shift+click above left the cursor on ORB-001
  });

  testWidgets('a picker edits every selected issue as one Batch: each file as if edited alone; one undo', (
    tester,
  ) async {
    final (rec, nav) = await pumpList(tester);
    await keys(tester, [j, x, j, j, j, j, x]); // ORB-008 and ORB-007
    expect(nav.selection.marked, {'ORB-008', 'ORB-007'});
    Future<void> pick(LogicalKeyboardKey key, String text, {bool multi = false}) async {
      await keys(tester, [key]);
      expect(find.textContaining('2 issues'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        text,
      );
      await keys(tester, [LogicalKeyboardKey.enter]);
      if (multi) await keys(tester, [LogicalKeyboardKey.escape]);
    }

    await pick(LogicalKeyboardKey.keyS, 'In Progress');
    await pick(LogicalKeyboardKey.keyL, 'app', multi: true);
    expect(rec.edits.map((e) => e.runtimeType), [Batch, Batch]);
    expect(
      [for (final e in rec.edits) (e as Batch).edits.map(describeEdit).join(' + ')],
      [
        'status of ORB-007 → In Progress + status of ORB-008 → In Progress',
        'app added to labels of ORB-007 + app added to labels of ORB-008',
      ],
    );
    await tester.runAsync(() async {
      for (final bulk in rec.edits.cast<Batch>()) {
        final dir = temp(copyFixture), alone = temp(copyFixture);
        final c = WorkspaceRepository(supportDir: support())
          ..clock = fixed
          ..lintDelay = const Duration(hours: 1);
        final one = WorkspaceRepository(supportDir: support())
          ..clock = fixed
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        await one.open(alone);
        final before = filesOf(dir);
        expect(await c.apply(bulk), isA<Applied>());
        for (final e in bulk.edits) {
          expect(await one.apply(e), isA<Applied>());
        }
        expect(filesOf(dir), filesOf(alone));
        expect(await c.undo(), isA<Applied>());
        expect(filesOf(dir), before);
        expect(c.canUndo, isFalse);
        await c.search?.close();
        await one.search?.close();
      }
    });
  });

  testWidgets('issues of several pods, selected in the workspace\'s Issues: status, priority and the labels they share '
      'are set as one; a milestone and a parent epic are refused', (tester) async {
    final (rec, nav) = await pumpList(tester);
    nav.go(const AllIssuesTarget());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('row-HAR-001')));
    await keys(tester, [x]);
    await tester.tap(find.byKey(const ValueKey('group-place:HAR'))); // folds Harbor away: Orbit's issues come up
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('row-ORB-018')));
    await keys(tester, [x]);
    expect(nav.selection.marked, {'HAR-001', 'ORB-018'});
    final picker = find.byKey(const ValueKey('picker'));

    // Status: what both pods have (here, the same workflow).
    await keys(tester, [LogicalKeyboardKey.keyS]);
    expect(find.text('Status · 2 issues'), findsOneWidget);
    await tester.enterText(find.descendant(of: picker, matching: find.byType(EditableText)), 'Todo');
    await keys(tester, [LogicalKeyboardKey.enter]);
    // Priority is the same everywhere.
    await keys(tester, [LogicalKeyboardKey.keyP]);
    expect(find.text('Priority · 2 issues'), findsOneWidget);
    await tester.enterText(find.descendant(of: picker, matching: find.byType(EditableText)), 'Low');
    await keys(tester, [LogicalKeyboardKey.enter]);
    expect(
      [for (final e in rec.edits) (e as Batch).edits.map(describeEdit).join(' + ')],
      ['status of HAR-001 → Todo + status of ORB-018 → Todo', 'priority of HAR-001 → 4 + priority of ORB-018 → 4'],
    );

    // Labels: only those both pods have, and Harbor and Orbit share none.
    await keys(tester, [LogicalKeyboardKey.keyL]);
    expect(find.text('Labels · 2 issues'), findsOneWidget);
    for (final label in [...rec.workspace!.pod('HAR')!.labels, ...rec.workspace!.pod('ORB')!.labels]) {
      expect(
        find.descendant(of: picker, matching: find.text(label)),
        findsNothing,
        reason: label,
      );
    }
    await keys(tester, [LogicalKeyboardKey.escape]);
    expect(picker, findsNothing);

    // A milestone and a parent epic are a project's: no picker, and it says why.
    for (final (key, shift) in [(LogicalKeyboardKey.keyM, false), (LogicalKeyboardKey.keyP, true)]) {
      rec.notice.value = null;
      await keys(tester, [key], hold: shift ? LogicalKeyboardKey.shiftLeft : null);
      expect(picker, findsNothing);
      expect(rec.notice.value?.text, 'The selected issues are in different pods');
    }
    expect(rec.edits, hasLength(2));
  });
}
