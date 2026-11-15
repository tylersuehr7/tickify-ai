import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/flat_svg.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// A team's Issues view, filters only where they mean something, editable issue sections, milestone statuses,
/// Settings' layout and footer, Write with AI, and no platform-specific words.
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
    Size size = const Size(1600, 1100),
    String? fixedName,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var ws = copyFixture();
    if (fixedName != null) {
      // Goldens: a path that is the same every run (it is drawn, and a random name draws differently).
      final fixed = Directory('${Directory.systemTemp.path}/$fixedName');
      if (fixed.existsSync()) fixed.deleteSync(recursive: true);
      ws = Directory(ws).renameSync(fixed.path).path;
    }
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

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened');
  }

  Finder within(String key, Finder f) => find.descendant(of: find.byKey(ValueKey(key)), matching: f);

  group('filters', () {
    testWidgets('Triage and Needs attention have no state filters; a team\'s Issues has them', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final t in [const TriageTarget('ORB'), const NeedsAttentionTarget()]) {
        nav.go(t);
        await tester.pumpAndSettle();
        for (final f in ['Ready', 'Blocked', 'Claimed', 'Show closed']) {
          expect(find.byKey(ValueKey('filter-$f')), findsNothing, reason: '$t $f');
        }
        expect(find.byKey(const ValueKey('group-by')), findsOneWidget, reason: '$t keeps Group');
      }
      nav.go(const TeamIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      for (final f in ['Ready', 'Blocked', 'Claimed', 'Show closed']) {
        expect(find.byKey(ValueKey('filter-$f')), findsOneWidget, reason: f);
      }
    });

    testWidgets('a filter left on in Triage before its chips went away no longer narrows it', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TeamIssuesTarget('ORB')); // anything, so the view options exist
      await tester.pumpAndSettle();
      final triage = c.workspace!.issues.values.where((i) => i.teamKey == 'ORB' && i.inTriage).toList();
      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      for (final i in triage.where((i) => !const {'Done', 'Canceled'}.contains(i.status))) {
        expect(find.byKey(ValueKey('row-${i.id}')), findsOneWidget, reason: i.id);
      }
    });
  });

  group('a team\'s Issues', () {
    testWidgets('sits under Triage in the sidebar and lists the team\'s issues not in Triage, by status', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      unawaited(c.apply(const SetTeamList('ORB', 'statuses', defaultTeamStatuses)));
      await until(tester, () => c.workspace!.teams['ORB']!.statuses.contains('Triage'));
      unawaited(c.apply(const SetProperty('ORB-018', 'status', 'Triage')));
      await until(tester, () => c.workspace!.issue('ORB-018')!.status == 'Triage');
      // Orbit's rows: its header, Triage, Issues, Projects, Documents.
      final labels = [
        for (var k = 11; k <= 15; k++)
          find
              .descendant(of: find.byKey(ValueKey('sidebar-$k')), matching: find.byType(Text))
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .firstWhere((d) => d.length > 1), // past a header's mark (its initial)
      ];
      expect(labels, ['Orbit', 'Triage', 'Issues', 'Projects', 'Library']);
      final open = c.workspace!.issues.values.where(
        (i) => i.teamKey == 'ORB' && i.status != 'Triage' && !const {'Done', 'Canceled'}.contains(i.status),
      );
      expect(within('sidebar-13', find.text('${open.length}')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sidebar-13')));
      await tester.pumpAndSettle();
      expect(nav.current, const TeamIssuesTarget('ORB'));
      expect(find.text('Group: Status'), findsOneWidget);
      expect(find.byKey(const ValueKey('row-ORB-018')), findsNothing, reason: 'in the Triage status');
      expect(find.byKey(const ValueKey('row-ORB-019')), findsOneWidget, reason: 'in the Triage folder, not status');
      expect(find.byKey(const ValueKey('row-ORB-007')), findsOneWidget, reason: 'a project issue');
      expect(find.byKey(const ValueKey('row-HAR-001')), findsNothing, reason: 'another team');
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('issue sections', () {
    testWidgets('Why is edited in place: only that section is written; Esc puts it back', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const IssueTarget('ORB-007'));
      await tester.pumpAndSettle();
      final path = '$ws/${c.workspace!.issue('ORB-007')!.path}';
      final before = File(path).readAsStringSync();
      await tester.tap(find.byKey(const ValueKey('section-edit-Why')));
      await tester.pumpAndSettle();
      final editor = within('section-editor-Why', find.byType(EditableText));
      expect(editor, findsOneWidget);
      expect(tester.widget<EditableText>(editor).controller.text, 'Lint is needed.');
      // Esc: nothing written.
      await tester.enterText(editor, 'Not this.');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('section-editor-Why')), findsNothing);
      expect(File(path).readAsStringSync(), before);
      // ⌘↵ saves.
      await tester.tap(find.byKey(const ValueKey('section-edit-Why')));
      await tester.pumpAndSettle();
      await tester.enterText(editor, 'Drift goes unnoticed.\n\nLint finds it.');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await until(tester, () => c.workspace!.issue('ORB-007')!.note.text.contains('Lint finds it.'));
      final after = File(path).readAsStringSync();
      expect(after, contains('## Why\nDrift goes unnoticed.\n\nLint finds it.\n\n## Scope\n'));
      expect(after.replaceAll(RegExp(r'updated: \S+'), ''), isNot(contains('Lint is needed.')));
      // Everything else is as it was.
      String rest(String s) =>
          s.replaceAll(RegExp(r'updated: \S+'), '').replaceAll(RegExp(r'## Why\n[\s\S]*?(?=## Scope)'), '');
      expect(rest(after), rest(before));
      expect(find.text('Lint finds it.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the properties panel no longer repeats the path (the path bar has it)', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const IssueTarget('ORB-007'));
      await tester.pumpAndSettle();
      final path = c.workspace!.issue('ORB-007')!.path;
      expect(within('issue-properties', find.text(path)), findsNothing);
      expect(find.byKey(const ValueKey('path-bar')), findsOneWidget);
    });
  });

  group('milestone statuses', () {
    testWidgets('are a table in Settings; a rename follows on the milestones, and pickers offer the team\'s list', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3600));
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-team')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      expect(find.text('Milestone Statuses'), findsOneWidget);
      for (final s in defaultMilestoneStatuses) {
        expect(find.byKey(ValueKey('mstatus-$s')), findsOneWidget, reason: s);
      }
      expect(within('mstatus-In Progress', find.text('3 milestones')), findsOneWidget);
      unawaited(
        c.apply(
          const SetTeamList(
            'ORB',
            'milestone_statuses',
            ['Planned', 'Building', 'In Review', 'Done'],
            renames: {'In Progress': 'Building'},
          ),
        ),
      );
      await until(tester, () => c.workspace!.project('P-ORB-001')!.milestones['M1']!.status == 'Building');
      expect(find.byKey(const ValueKey('mstatus-Building')), findsOneWidget);
      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('milestone-status')));
      await tester.pumpAndSettle();
      expect(find.text('Building'), findsWidgets);
      expect(find.text('In Progress'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('settings layout', () {
    testWidgets('the cards are centred in a wide window, with the studio\'s mark at the foot', (tester) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(2400, 4000));
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      final canvas = tester.getRect(find.byKey(const ValueKey('settings')));
      final card = tester.getRect(find.byKey(const ValueKey('section-Appearance')));
      expect(card.width, lessThanOrEqualTo(760));
      expect((card.center.dx - canvas.center.dx).abs(), lessThan(2), reason: 'centred');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
      final mark = find.byKey(const ValueKey('made-by'));
      expect(mark, findsOneWidget);
      expect((tester.getRect(mark).center.dx - canvas.center.dx).abs(), lessThan(2));
      final logo = tester.getRect(within('made-by', find.byType(CustomPaint)).last);
      expect(logo.height, 36);
      expect(logo.width, greaterThan(100), reason: 'drawn at its aspect ratio');
      expect(tester.getRect(mark).top, greaterThan(tester.getRect(find.byKey(const ValueKey('section-About'))).bottom));
    });

    test('the logo SVG parses to its paths, clipped, and is aligned by its ink', () {
      final svg = parseFlatSvg(File('assets/suehr-studios-full-logo.svg').readAsStringSync());
      expect(svg.shapes, hasLength(8));
      expect(svg.shapes.take(6).every((s) => s.clip == const Rect.fromLTWH(0, 40, 240, 154)), isTrue);
      expect(svg.shapes.skip(6).every((s) => s.clip == null), isTrue);
      expect(svg.shapes.first.color, const Color(0xFF9988CC));
      final b = svg.bounds;
      // The viewBox is 598x229; the ink starts 40 down and ends above the bottom.
      expect(b.top, closeTo(40, 1));
      expect(b.left, closeTo(0, 1));
      expect(b.bottom, lessThan(200));
      expect(b.right, greaterThan(560));
    });

    test('path data: relative and absolute commands, smooth curves, close', () {
      final p = parseSvgPath('M10 10h20v20H10Z m5 5 l5 0 l0 5 z M0 0 C0 10 10 10 10 0 S20 -10 20 0');
      final b = p.getBounds();
      expect(b.left, 0);
      expect(b.right, 30);
      expect(b.bottom, 30);
      expect(parseSvgPath('M1.5.5L3 3').getBounds(), const Rect.fromLTRB(1.5, .5, 3, 3));
    });
  });

  group('write with AI', () {
    testWidgets('issues, milestones and project overviews have it; it opens a drafting prompt', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      Future<String> open() async {
        await tester.tap(find.byKey(const ValueKey('write-with-ai')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('prompt')), findsOneWidget);
        final text = (tester.widget(within('prompt-text', find.byType(Text))) as Text).data!;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        return text;
      }

      nav.go(const IssueTarget('ORB-007'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-prompt')), findsOneWidget, reason: 'next to the work prompt');
      await tester.tap(find.byKey(const ValueKey('write-with-ai')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Write with AI · ORB-007 Lint'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final issue = await open();
      expect(issue, startsWith('Write up issue ORB-007 "Lint"'));
      expect(issue, contains('tickify add-criterion ORB-007'));
      expect(issue, contains('`## Why`'));

      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      expect(await open(), startsWith('Write up milestone M1'));

      nav.go(const ProjectTarget('P-ORB-001'));
      nav.setTab('P-ORB-001', ProjectTab.overview);
      await tester.pumpAndSettle();
      expect(await open(), startsWith('Write the overview of project P-ORB-001'));
    });
  });

  testWidgets('goldens: a team\'s Issues, editing Why, Write with AI, the foot of Settings', (tester) async {
    final (:c, :nav, :ws) = await boot(tester, fixedName: 'tks_golden_issues_view');
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    nav.go(const TeamIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    await golden('team_issues_dark');
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('section-edit-Why')));
    await tester.pumpAndSettle();
    await golden('section_edit_dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('write-with-ai')));
    await tester.pumpAndSettle();
    await golden('write_with_ai_dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(2000, 1100);
    nav.go(const SettingsTarget());
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const ValueKey('settings')), const Offset(0, -6000));
    await tester.pumpAndSettle();
    await golden('settings_foot_dark');
  });

  test('no platform-specific words in what the app shows (Mac, macOS, Finder)', () {
    final hits = <String>[];
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final (k, line) in f.readAsLinesSync().indexed) {
        final code = line.trimLeft();
        if (code.startsWith('//')) continue;
        for (final m in RegExp(r"'([^'\\]|\\.)*'").allMatches(code)) {
          if (RegExp(r'\bMac\b|macOS|Finder\b').hasMatch(m[0]!)) hits.add('${f.path}:${k + 1}: ${m[0]}');
        }
      }
    }
    expect(hits, isEmpty);
  });
}
