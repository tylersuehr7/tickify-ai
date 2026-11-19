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
    addTearDown(() => tester.runAsync(() async => rec.search?.close()));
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
    await c.search?.close();
    return (r, dir);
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
    Future<void> pick(String chip, String text) async {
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

    Future<Edit> move() async {
      rec.edits.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(rec.edits, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); // the recorder refused it, so the dialog is still open
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move')), findsNothing);
      return rec.edits.single;
    }

    // ORB-008 to another project, from the sidebar's Project row.
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'P-ORB-002');
    await pick('milestone', 'M1');
    await pick('parent', 'ORB-014');
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/move_dark.png'));
    final toProject = await move();
    // ORB-008 out of its project (the pod's own issues).
    await tester.tap(find.byKey(const ValueKey('edit-move')));
    await tester.pumpAndSettle();
    await pick('where', 'No project');
    final toTriage = await move();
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

    await tester.runAsync(() async {
      final base = filesOf(temp(copyFixture));
      for (final (golden, edit) in [
        ('move-to-other-project', toProject),
        ('move-to-triage', toTriage),
        ('move-from-triage', fromTriage),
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
}
