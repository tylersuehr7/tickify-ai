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

import 'support/fixture.dart';
import 'support/pump.dart';

final goldens = '${Directory.current.path}/../tickify_core/test/goldens/edits';

/// Records edits instead of writing them, so widget tests stay free of file IO in the fake-time zone.
class Recorder extends WorkspaceRepository {
  Recorder(String support) : super(supportDir: support);
  final edits = <Edit>[];

  @override
  Future<ApplyResult> apply(Edit edit, {bool history = true, bool announce = true}) async {
    edits.add(edit);
    return Rejected(Problem('recorded', 'recorded', path: ''));
  }
}

Map<String, String> filesOf(String root) => {
  for (final f in Directory(root).listSync(recursive: true).whereType<File>())
    if (!f.path.substring(root.length).split('/').any((s) => s.startsWith('.')))
      f.path.substring(root.length + 1): f.readAsStringSync(),
};

void main() {
  late List<String> temps;
  setUp(() => temps = []);
  tearDown(() {
    for (final t in temps) {
      Directory(t).deleteSync(recursive: true);
    }
  });
  String temp(String Function() make) => make()..let(temps.add);

  Future<(Recorder, Nav)> pumpShell(WidgetTester tester, String ws, NavTarget at) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = Recorder(temp(() => Directory.systemTemp.createTempSync('tks_support_').path));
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

  Future<void> press(WidgetTester tester, String key) async {
    if (key == 'Shift+P') {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    } else {
      await tester.sendKeyEvent(
        LogicalKeyboardKey(LogicalKeyboardKey.keyA.keyId + key.codeUnitAt(0) - 'A'.codeUnitAt(0)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text, {bool enter = true}) async {
    await tester.enterText(
      find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
      text,
    );
    await tester.pumpAndSettle();
    if (enter) {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('each picker makes the M2 golden file change for its row of the UI → Markdown table', (tester) async {
    final ws = temp(copyFixture);
    final (rec, nav) = await pumpShell(tester, ws, const WorkspaceTarget());
    // golden case, issue, key, what to type
    const cases = [
      ('status-change', 'ORB-007', 'S', 'In Progress'),
      ('priority-change-syncs-header', 'ORB-007', 'P', 'Urgent'),
      ('milestone-change-syncs-header', 'ORB-008', 'M', 'M1 Writers'),
      ('parent-set-by-id', 'HAR-009', 'Shift+P', 'HAR-006'),
      ('parent-clear', 'ORB-008', 'Shift+P', 'No parent'),
      ('label-add', 'ORB-007', 'L', 'docs'),
      ('label-remove-last', 'ORB-007', 'L', 'core'),
      ('blocker-add-by-id', 'ORB-008', 'B', 'ORB-007'),
      ('blocker-remove-by-id', 'ORB-007', 'B', 'ORB-002'),
      ('waiting-on-add', 'ORB-007', 'W', 'Human'),
      ('waiting-on-remove', 'ORB-005', 'W', 'None'),
    ];
    final recorded = <String, Edit>{};
    for (final (name, issue, key, text) in cases) {
      nav.go(IssueTarget(issue));
      await tester.pumpAndSettle();
      rec.edits.clear();
      await press(tester, key);
      expect(find.byKey(const ValueKey('picker')), findsOneWidget, reason: name);
      await type(tester, text);
      expect(rec.edits, hasLength(1), reason: name);
      recorded[name] = rec.edits.single;
      if (find.byKey(const ValueKey('picker')).evaluate().isNotEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape); // multi pickers stay open
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('picker')), findsNothing, reason: name);
    }
    // Now write each recorded edit for real, on a fresh copy, at the golden's time, and compare every file.
    await tester.runAsync(() async {
      final base = filesOf(ws);
      for (final MapEntry(key: name, value: edit) in recorded.entries) {
        final dir = temp(copyFixture);
        final support = temp(() => Directory.systemTemp.createTempSync('tks_support_').path);
        final j = jsonDecode(File('$goldens/$name/edit.json').readAsStringSync()) as Map<String, Object?>;
        final c = WorkspaceRepository(supportDir: support)
          ..clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        expect(await c.apply(edit), isA<Applied>(), reason: name);
        final after = Directory('$goldens/$name/after');
        final expected = {...base, ...filesOf(after.path)};
        expect(filesOf(dir), expected, reason: name);
        await c.stopBackgroundWork();
      }
    });
  });

  testWidgets('keys act on the list selection and the peek; typing filters; the sidebar opens pickers', (tester) async {
    final ws = temp(copyFixture);
    final (rec, nav) = await pumpShell(tester, ws, const MilestoneTarget('P-ORB-001', 'M0'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await press(tester, 'S');
    expect(find.text('Status · ORB-008'), findsOneWidget);
    await type(tester, 'prog', enter: false);
    expect(find.byKey(const ValueKey('pick-In Progress')), findsOneWidget);
    expect(find.byKey(const ValueKey('pick-Todo')), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      rec.edits.single,
      isA<SetProperty>().having((e) => '${e.issue} ${e.key} ${e.value}', 'edit', 'ORB-008 status In Progress'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space); // peek
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('peek')), findsOneWidget);
    await press(tester, 'P');
    expect(find.text('Priority · ORB-008'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picker')), findsNothing);
    expect(find.byKey(const ValueKey('peek')), findsOneWidget); // Esc closed the picker only
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edit-milestone')));
    await tester.pumpAndSettle();
    expect(find.text('Milestone · ORB-007'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/picker_dark.png'));
  });

  testWidgets('template properties are edited by kind: people, date, number, text, link', (tester) async {
    // The workspace's one issue template (it already has reviewers and estimate) gets four more properties.
    const extra = 'due: YYYY-MM-DD\npoints: 0\nnotes: ""\nspec: "[[ORB-001]]"\n';
    String withSchema() {
      final dir = copyFixture();
      final t = File('$dir/.templates/Issue.md');
      t.writeAsStringSync(t.readAsStringSync().replaceFirst('created: YYYY-MM-DD\n', '${extra}created: YYYY-MM-DD\n'));
      return dir;
    }

    final ws = temp(withSchema);
    final (rec, _) = await pumpShell(tester, ws, const IssueTarget('ORB-007'));
    Future<void> edit(String key, List<String> inputs, {String? error}) async {
      await tester.ensureVisible(find.byKey(ValueKey('edit-$key')));
      await tester.tap(find.byKey(ValueKey('edit-$key')));
      await tester.pumpAndSettle();
      expect(find.text('$key · ORB-007'), findsOneWidget);
      for (final t in inputs) {
        await type(tester, t);
      }
      if (error != null) expect(find.textContaining(error), findsOneWidget);
      if (find.byKey(const ValueKey('picker')).evaluate().isNotEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    }

    await edit('reviewers', ['Sam', 'Dana']); // a member, then someone new
    await edit('due', ['12/01'], error: 'is not a date');
    await edit('due', ['2026-12-01']);
    await edit('points', ['lots'], error: 'is not a number');
    await edit('points', ['5']);
    await edit('notes', ['hello there']);
    await edit('spec', ['ORB-002']);
    await edit('estimate', ['2']); // empty in the template; a number because another issue has 0.5
    final edits = List.of(rec.edits);
    expect(edits.map(describeEdit), [
      'Sam added to reviewers of ORB-007',
      'Dana added to reviewers of ORB-007',
      'due of ORB-007 → 2026-12-01',
      'points of ORB-007 → 5',
      'notes of ORB-007 → hello there',
      'spec of ORB-007 → [[ORB-002]]',
      'estimate of ORB-007 → 2',
    ]);
    await tester.runAsync(() async {
      final dir = temp(withSchema);
      final c = WorkspaceRepository(supportDir: temp(() => Directory.systemTemp.createTempSync('tks_support_').path))
        ..lintDelay = const Duration(hours: 1);
      await c.open(dir);
      for (final e in edits) {
        expect(await c.apply(e), isA<Applied>(), reason: '$e');
      }
      final i = c.workspace!.issue('ORB-007')!;
      final n = i.note;
      expect(
        [n['reviewers'], n['due'], n['points'], n['notes'], n['spec'], n['estimate']],
        [
          ['Sam', 'Dana'],
          '2026-12-01',
          5,
          'hello there',
          '[[ORB-002]]',
          2,
        ],
      );
      expect(n.text, contains('spec: "[[ORB-002]]"'));
      expect(
        lint(c.workspace!, now: DateTime.now()).where((p) => p.path == i.path && p.severity == Severity.error),
        isEmpty,
      );
      await c.stopBackgroundWork();
    });
  });
}

extension<T> on T {
  void let(void Function(T) f) => f(this);
}
