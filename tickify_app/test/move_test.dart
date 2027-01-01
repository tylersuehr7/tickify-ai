import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/edit_results.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'picker_test.dart' show Recorder, filesOf;
import 'support/fixture.dart';
import 'support/pump.dart';

final goldens = '${Directory.current.path}/../tickify_core/test/goldens';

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

  /// A vault-v2 copy where ORB-008 has a status Orbit doesn't define, so the board grows a "Doing" column.
  String withDoing() {
    final dir = copyFixture();
    final f = File('$dir/Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md');
    f.writeAsStringSync(f.readAsStringSync().replaceFirst('status: Backlog', 'status: Doing'));
    return dir;
  }

  Future<(Recorder, Nav)> pumpShell(
    WidgetTester tester,
    String ws,
    NavTarget at, {
    Size size = const Size(1600, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = Recorder(support());
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav()..go(at);
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => stopRepository(tester, rec));
    return (rec, nav);
  }

  /// Applies [edit] for real on a fresh copy made by [make], at [now]; returns the result and the copy.
  Future<(ApplyResult, String)> applyFor(
    Edit edit,
    String Function() make, {
    String now = '2026-11-12T10:00:00-05:00',
  }) async {
    final dir = temp(make);
    final c = WorkspaceRepository(supportDir: support())
      ..clock = Clock.fixed(DateTime.parse(now), offset: const Duration(hours: -5))
      ..lintDelay = const Duration(hours: 1);
    await c.open(dir);
    final r = await c.apply(edit);
    await c.stopBackgroundWork();
    return (r, dir);
  }

  /// Chooses [text] in the picker of the move dialog's [chip] (`where`, `milestone`, `parent`).
  Future<void> pickInDialog(WidgetTester tester, String chip, String text) async {
    await tester.tap(find.byKey(ValueKey('move-$chip')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
      text,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
  }

  /// Presses Move in the dialog and closes it; returns the edit it sent to [rec].
  Future<Edit> sendMove(WidgetTester tester, Recorder rec) async {
    rec.edits.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(rec.edits, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape); // the recorder refused it, so the dialog is still open
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('move')), findsNothing);
    return rec.edits.single;
  }

  Future<void> drag(WidgetTester tester, String card, String column) async {
    final g = await tester.startGesture(tester.getCenter(find.byKey(ValueKey('card-$card'))));
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    await g.moveTo(tester.getCenter(find.byKey(ValueKey('drop-$column'))));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('dragging a card to another column sets its status (the golden); an unknown column is refused', (
    tester,
  ) async {
    final ws = temp(withDoing);
    final (rec, _) = await pumpShell(tester, ws, const MilestoneTarget('P-ORB-001', 'M0'), size: const Size(2600, 900));
    await tester.tap(find.text('Board'));
    await tester.pumpAndSettle();
    await drag(tester, 'ORB-007', 'In Progress');
    await drag(tester, 'ORB-007', 'Todo'); // its own column: nothing
    await drag(tester, 'ORB-007', 'Doing');
    expect(rec.edits.map(describeEdit), ['status of ORB-007 → In Progress', 'status of ORB-007 → Doing']);
    await tester.runAsync(() async {
      var (r, dir) = await applyFor(rec.edits[0], copyFixture);
      expect(r, isA<Applied>());
      expect(filesOf(dir), {...filesOf(temp(copyFixture)), ...filesOf('$goldens/edits/status-change/after')});
      final before = filesOf(temp(withDoing));
      (r, dir) = await applyFor(rec.edits[1], withDoing);
      expect((r as Rejected).problem.code, 'rule-status-unknown');
      expect(filesOf(dir), before);
    });
  });

  testWidgets('the move dialog (sidebar and palette) makes the M2 move goldens', (tester) async {
    final ws = temp(copyFixture);
    final (rec, nav) = await pumpShell(tester, ws, const IssueTarget('ORB-008'));
    Future<void> pick(String chip, String text) => pickInDialog(tester, chip, text);

    String effect() => tester
        .widget<Text>(find.descendant(of: find.byKey(const ValueKey('move-effect')), matching: find.byType(Text)).first)
        .data!;

    Future<Edit> move() => sendMove(tester, rec);

    // ORB-008 to another project, from the sidebar's Project row.
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'P-ORB-002');
    await pick('milestone', 'M1');
    await pick('parent', 'ORB-014');
    expect(effect(), 'The ID stays; every link to it is rewritten.'); // another project of its pod
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/move_dark.png'));
    final toProject = await move();
    // ORB-008 out of its project (the pod's own issues).
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'No project');
    expect(
      find.descendant(of: find.byKey(const ValueKey('move-where')), matching: find.text('To: Orbit · No project')),
      findsOneWidget,
    );
    expect(effect(), 'The ID stays; every link to it is rewritten.');
    final toTriage = await move();
    // ORB-008 to a project of another pod: it gets that pod's next ID, and the dialog says so before it happens.
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'P-HAR-001');
    expect(
      find.descendant(of: find.byKey(const ValueKey('move-where')), matching: find.text('To: P-HAR-001 Portal')),
      findsOneWidget,
    );
    expect(
      effect(),
      'In Harbor it becomes HAR-011. Links follow, and ORB-008 still finds it. The label docs stays behind.',
    );
    final toOtherPod = await move() as MoveIssue;
    expect((toOtherPod.toPod, toOtherPod.toProject), ('HAR', 'P-HAR-001'));
    // ORB-008 to another pod's own issues.
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'Harbor · No project');
    expect(
      effect(),
      'In Harbor it becomes HAR-011. Links follow, and ORB-008 still finds it. The label docs stays behind.',
    );
    final toOtherPodOwn = await move() as MoveIssue;
    expect((toOtherPodOwn.toPod, toOtherPodOwn.toProject), ('HAR', null));
    // ORB-018 (no project) into a project, from the palette.
    nav.go(const IssueTarget('ORB-018'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('palette-item-move')));
    await tester.pumpAndSettle();
    await pick('where', 'P-ORB-001');
    await pick('milestone', 'M1');
    await pick('parent', 'ORB-010');
    final fromTriage = await move();
    // ORB-018 out of every pod, from the palette again.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('palette-item-move')));
    await tester.pumpAndSettle();
    await pick('where', 'No pod');
    expect(
      find.descendant(of: find.byKey(const ValueKey('move-where')), matching: find.text('To: No pod')),
      findsOneWidget,
    );
    expect(
      effect(),
      'In no pod it becomes NOPOD-001. Links follow, and ORB-018 still finds it. The label core stays behind.',
    );
    final toNoPod = await move();

    await tester.runAsync(() async {
      final base = filesOf(temp(copyFixture));
      for (final (golden, edit) in [
        ('move-to-other-project', toProject),
        ('move-to-triage', toTriage),
        ('move-from-triage', fromTriage),
        ('move-to-other-pod', toOtherPod),
        ('move-to-other-pod-own-issues', toOtherPodOwn),
        ('move-to-no-pod', toNoPod),
      ]) {
        final j = jsonDecode(File('$goldens/moves/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
        final (r, dir) = await applyFor(edit, copyFixture, now: j['now']! as String);
        expect(r, isA<Applied>(), reason: golden);
        final expected = {...base, ...filesOf('$goldens/moves/$golden/after')};
        for (final m in (r as Applied).plan.changes.whereType<Move>()) {
          expected.remove(m.from);
        }
        expect(filesOf(dir), expected, reason: golden);
      }
    });
  });

  testWidgets('out of its project, with an epic of the pod\'s own as its parent (the golden)', (tester) async {
    const golden = 'move-out-of-project-with-parent';
    final j = jsonDecode(File('$goldens/moves/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
    // The fixture has no epic outside a project: the golden brings one.
    String withEpic() {
      final dir = copyFixture();
      (j['files']! as Map).forEach((path, text) => File('$dir/$path').writeAsStringSync(text as String));
      return dir;
    }

    final (rec, _) = await pumpShell(tester, temp(withEpic), const IssueTarget('ORB-008'));
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pickInDialog(tester, 'where', 'No project');
    await pickInDialog(tester, 'parent', 'ORB-021');
    final edit = await sendMove(tester, rec) as MoveIssue;
    expect((edit.toPod, edit.toProject, edit.parent), ('ORB', null, 'ORB-021'));
    await tester.runAsync(() async {
      final (r, dir) = await applyFor(edit, withEpic, now: j['now']! as String);
      expect(r, isA<Applied>());
      final expected = {...filesOf(temp(withEpic)), ...filesOf('$goldens/moves/$golden/after')};
      for (final m in (r as Applied).plan.changes.whereType<Move>()) {
        expected.remove(m.from);
      }
      expect(filesOf(dir), expected);
    });
  });

  testWidgets('moving to another pod gives the issue that pod\'s next ID; the page, Back and the selection follow it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = temp(copyFixture);
    final c = WorkspaceRepository(supportDir: support());
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
    });
    // Its milestone's Issues, with the cursor on it, then its page.
    final nav = Nav()..go(const MilestoneTarget('P-ORB-001', 'M0'));
    nav.selection.select('ORB-008');
    nav.go(const IssueTarget('ORB-008'));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('move-where')));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('picker'));
    // Every project of every pod, each pod's own issues, and no pod; never where it is now.
    for (final place in ['P-ORB-002 Docs', 'Orbit · No project', 'Harbor · No project', 'P-HAR-001 Portal', 'No pod']) {
      expect(
        find.descendant(of: picker, matching: find.text(place)),
        findsOneWidget,
        reason: place,
      );
    }
    expect(find.descendant(of: picker, matching: find.text('P-ORB-001 Engine')), findsNothing);
    await tester.tap(find.descendant(of: picker, matching: find.text('P-HAR-001 Portal')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('move-effect')),
        matching: find.textContaining('it becomes HAR-011'),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    for (var k = 0; k < 240 && c.workspace!.issue('HAR-011') == null; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    final moved = c.workspace!.issue('HAR-011');
    expect(moved, isNotNull);
    expect((moved!.podKey, moved.projectId, moved.title), ('HAR', 'P-HAR-001', 'Docs pass'));
    expect(c.workspace!.issue('ORB-008'), isNull);
    expect(c.workspace!.index.resolveIssue('ORB-008')?.id, 'HAR-011', reason: 'the old ID still finds it');
    expect(File('$ws/Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md').existsSync(), isFalse);
    expect(
      File('$ws/Pods/HAR/Projects/P-HAR-001/Issues/HAR-011.md').readAsStringSync(),
      allOf(contains('id: HAR-011'), contains('aliases:\n  - ORB-008')),
    );
    // The dialog is closed, and the page goes on showing the issue, under its new ID; so does the cursor.
    expect(find.byKey(const ValueKey('move')), findsNothing);
    expect(nav.current, const IssueTarget('HAR-011'));
    expect(nav.selection.current, 'HAR-011');
    expect(find.textContaining('Docs pass'), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });
}
