import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/flat_svg.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/issues/issue_list.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// A pod's Issues view, filters only where they mean something, editable issue sections, milestone statuses,
/// Settings' layout and footer, and no platform-specific words.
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
    final c = WorkspaceRepository(supportDir: support)
      ..userName = 'Tyler'
      ..clock = fixtureClock;
    addTearDown(() => stopRepository(tester, c));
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

  Finder within(String key, Finder f) => find.descendant(of: find.byKey(ValueKey(key)), matching: f);

  const chips = ['Triage', 'Ready', 'Blocked', 'Claimed', 'Show closed', 'Waiting on Human'];
  Finder chip(String label) => find.byKey(ValueKey('filter-$label'));
  Finder row(String id) => find.byKey(ValueKey('row-$id'));
  Finder groupHead(String key) => find.byKey(ValueKey('group-$key'));

  /// The texts of a filter chip: its label, then its count when it has one.
  List<String> chipTexts(WidgetTester tester, String label) => [
    for (final e in find.descendant(of: chip(label), matching: find.byType(Text)).evaluate()) (e.widget as Text).data!,
  ];

  group('filters', () {
    testWidgets('Needs attention has no state filters; a pod\'s Issues and the workspace\'s have them, Triage first', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const NeedsAttentionTarget());
      await tester.pumpAndSettle();
      for (final f in chips) {
        expect(chip(f), findsNothing, reason: 'Needs attention: $f');
      }
      expect(find.byKey(const ValueKey('group-by')), findsOneWidget, reason: 'Needs attention keeps Group');
      for (final t in [const PodIssuesTarget('ORB'), const WorkspaceIssuesTarget()]) {
        nav.go(t);
        await tester.pumpAndSettle();
        for (final f in chips) {
          expect(chip(f), findsOneWidget, reason: '$t $f');
        }
        // In that order, left to right: Triage is the first chip, left of Ready.
        final lefts = [for (final f in chips) tester.getRect(chip(f)).left];
        expect(lefts, [...lefts]..sort(), reason: '$t');
        expect(tester.getRect(chip('Triage')).right, lessThan(tester.getRect(chip('Ready')).left), reason: '$t');
        expect(find.byKey(const ValueKey('group-by')), findsOneWidget, reason: '$t keeps Group');
      }
    });

    testWidgets('a filter left on for a view that has no chips does not narrow it', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      // Needs attention remembered a query with filters on (from when it had chips): none of them applies.
      nav.memory.queries['needs-attention'] = const IssueQuery(
        statuses: {'In Review'},
        groupBy: GroupBy.project,
        triage: true,
        ready: true,
        blocked: true,
      );
      final review = c.workspace!.issues.values.where((i) => i.status == 'In Review').toList();
      expect(review.map((i) => i.id), unorderedEquals(['HAR-001', 'HAR-003', 'ORB-003']));
      nav.go(const NeedsAttentionTarget());
      await tester.pumpAndSettle();
      for (final i in review) {
        expect(row(i.id), findsOneWidget, reason: i.id);
      }
    });

    testWidgets('with the Triage filter on, only issues in the Triage status are listed, with or without a project', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      // ORB-018 (no project) is in Triage; ORB-019 (no project, Todo) is not; ORB-008 (in a project) is put in it.
      unawaited(c.apply(const SetProperty('ORB-008', 'status', 'Triage')));
      await pumpUntil(tester, () => c.workspace!.issue('ORB-008')!.status == 'Triage');
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      // A pod's Issues lists them all, Triage first (it is the first status); the chip says how many those are.
      for (final id in ['ORB-018', 'ORB-008', 'ORB-019']) {
        expect(find.byKey(ValueKey('row-$id')), findsOneWidget, reason: id);
      }
      expect(
        tester.getRect(find.byKey(const ValueKey('group-status:Triage'))).top,
        lessThan(tester.getRect(find.byKey(const ValueKey('group-status:Todo'))).top),
      );
      expect(within('filter-Triage', find.text('2')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filter-Triage')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('row-ORB-018')), findsOneWidget);
      expect(find.byKey(const ValueKey('row-ORB-008')), findsOneWidget);
      expect(find.byKey(const ValueKey('row-ORB-019')), findsNothing);
      expect(find.text('Orbit · 2 issues'), findsOneWidget);
      expect(find.textContaining('not shown'), findsNothing); // nothing is left out: Triage is the status
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the Triage chip counts what is in Triage and, turned on, shows only that; nothing there: the '
        'Triage scene', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      // Orbit has one issue in Triage (ORB-018): the chip says so, whatever else is filtered.
      expect(chipTexts(tester, 'Triage'), ['Triage', '1']);
      expect(tester.widget<TFilterChip>(chip('Triage')).active, isFalse);
      expect(find.text('Orbit · 17 issues'), findsOneWidget);
      expect(row('ORB-018'), findsOneWidget);
      expect(row('ORB-019'), findsOneWidget);
      await tester.tap(chip('Ready'));
      await tester.pumpAndSettle();
      expect(chipTexts(tester, 'Triage'), ['Triage', '1']);
      await tester.tap(chip('Ready'));
      await tester.pumpAndSettle();

      // On: only the issues whose status is Triage.
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      expect(tester.widget<TFilterChip>(chip('Triage')).active, isTrue);
      expect(nav.memory.queries['issues:ORB']!.triage, isTrue);
      expect(find.text('Orbit · 1 issue'), findsOneWidget);
      expect(row('ORB-018'), findsOneWidget);
      expect(find.byType(IssueRowView), findsOneWidget);
      expect(row('ORB-019'), findsNothing, reason: 'no project, but past Triage (Todo)');
      expect(groupHead('status:Triage'), findsOneWidget);
      expect(groupHead('status:Todo'), findsNothing);
      expect(find.byKey(const ValueKey('triage-empty')), findsNothing);

      // The issue is given a status: nothing is left in Triage. The chip loses its count, the list says it is clear.
      unawaited(c.apply(const SetProperty('ORB-018', 'status', 'Todo')));
      await pumpUntil(tester, () => c.workspace!.issue('ORB-018')!.status == 'Todo');
      expect(chipTexts(tester, 'Triage'), ['Triage']);
      expect(find.byKey(const ValueKey('triage-empty')), findsOneWidget);
      expect(within('triage-empty', find.text('Triage is clear')), findsOneWidget);
      expect(find.byKey(const ValueKey('issues-empty')), findsNothing);
      expect(find.byType(IssueRowView), findsNothing);
      expect(find.text('Orbit · 0 issues'), findsOneWidget);
      // Off again: everything is back, ORB-018 among the Todo issues.
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('triage-empty')), findsNothing);
      expect(row('ORB-018'), findsOneWidget);
      expect(groupHead('status:Triage'), findsNothing);
      expect(find.text('Orbit · 17 issues'), findsOneWidget);

      // A pod with nothing in Triage: no count on the chip; on, the Triage scene, not "Nothing matches".
      nav.go(const PodIssuesTarget('HAR'));
      await tester.pumpAndSettle();
      expect(chipTexts(tester, 'Triage'), ['Triage']);
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('triage-empty')), findsOneWidget);
      expect(find.byKey(const ValueKey('issues-empty')), findsNothing);
      // Another filter that leaves nothing is not Triage's scene.
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      await tester.tap(chip('Waiting on Human'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('triage-empty')), findsNothing);
      expect(within('issues-empty', find.text('Nothing matches')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the workspace\'s Issues counts Triage over everything it lists', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const WorkspaceIssuesTarget());
      await tester.pumpAndSettle();
      expect(chipTexts(tester, 'Triage'), ['Triage', '1']);
      expect(find.text('Workspace · 25 issues'), findsOneWidget);
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      expect(find.text('Workspace · 1 issue'), findsOneWidget);
      expect(row('ORB-018'), findsOneWidget);
      expect(find.byType(IssueRowView), findsOneWidget);
      // Only Orbit has something in Triage: its group alone is left.
      expect(groupHead('place:ORB'), findsOneWidget);
      expect(groupHead('place:HAR'), findsNothing);
    });
  });

  group('a pod\'s Issues', () {
    testWidgets('is the pod\'s first row in the sidebar and lists all the pod\'s issues, those in Triage first, by '
        'status', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      expect(c.workspace!.issue('ORB-018')!.status, 'Triage'); // as the fixture has it
      // Orbit's rows: its header, Issues, Projects, Library (Triage is not a row).
      final entries = sidebarEntries(c.workspace!, now: c.clock.now());
      final header = entries.indexWhere((e) => e.header && e.pod == 'ORB');
      expect(header, 9);
      final labels = [
        for (var k = header; k < entries.length; k++)
          find
              .descendant(of: find.byKey(ValueKey('sidebar-$k')), matching: find.byType(Text))
              .evaluate()
              .map((e) => (e.widget as Text).data ?? '')
              .firstWhere((d) => d.length > 1), // past a header's mark (its initial)
      ];
      expect(labels, ['Orbit', 'Issues', 'Projects', 'Library']);
      expect(find.descendant(of: find.byKey(const ValueKey('pod-ORB')), matching: find.text('Triage')), findsNothing);
      // The row counts the pod's open issues, the one in Triage too.
      final open = c.workspace!.issues.values.where((i) => i.podKey == 'ORB' && !i.isClosed);
      expect(open.where((i) => i.inTriage), hasLength(1));
      expect(open, hasLength(17));
      final issuesRow = 'sidebar-${header + 1}';
      expect(within(issuesRow, find.text('${open.length}')), findsOneWidget);
      await tester.tap(find.byKey(ValueKey(issuesRow)));
      await tester.pumpAndSettle();
      expect(nav.current, const PodIssuesTarget('ORB'));
      expect(find.text('Group: Status'), findsOneWidget);
      expect(find.text('Orbit · ${open.length} issues'), findsOneWidget);
      expect(row('ORB-018'), findsOneWidget, reason: 'in the Triage status: listed with the rest now');
      expect(row('ORB-019'), findsOneWidget, reason: 'no project, and past Triage (Todo)');
      expect(row('ORB-007'), findsOneWidget, reason: 'a project issue');
      expect(row('HAR-001'), findsNothing, reason: 'another pod');
      expect(row('ORB-002'), findsNothing, reason: 'Done: closed issues are left out at first');
      // By status in the pod's workflow order: Triage is the first group, with its one issue under it.
      final groups = ['Triage', 'Backlog', 'Todo', 'In Progress', 'In Review'];
      final tops = [for (final g in groups) tester.getRect(groupHead('status:$g')).top];
      expect(tops, [...tops]..sort());
      expect(tester.getRect(groupHead('status:Triage')).top, lessThan(tester.getRect(row('ORB-018')).top));
      expect(tester.getRect(row('ORB-018')).top, lessThan(tester.getRect(groupHead('status:Backlog')).top));
      expect(within('group-status:Triage', find.text('1')), findsOneWidget);
      expect(within('group-status:Todo', find.text('10')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a click on a group\'s header folds the group away, another opens it; the view remembers', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      final todo = c.workspace!.issues.values.where((i) => i.podKey == 'ORB' && i.status == 'Todo').toList();
      expect(todo, hasLength(10));
      for (final i in todo) {
        expect(row(i.id), findsOneWidget, reason: i.id);
      }
      final rowsBefore = find.byType(IssueRowView).evaluate().length;
      expect(rowsBefore, 17);
      final below = tester.getRect(groupHead('status:In Progress')).top;

      await tester.tap(groupHead('status:Todo'));
      await tester.pumpAndSettle();
      // Its issues are gone from the list; its header stays, with its count; the groups below close up.
      for (final i in todo) {
        expect(row(i.id), findsNothing, reason: i.id);
      }
      expect(groupHead('status:Todo'), findsOneWidget);
      expect(within('group-status:Todo', find.text('10')), findsOneWidget);
      expect(find.byType(IssueRowView).evaluate().length, rowsBefore - todo.length);
      expect(tester.getRect(groupHead('status:In Progress')).top, below - todo.length * ThemeTokens.rowHeight);
      expect(row('ORB-018'), findsOneWidget); // the other groups are as they were
      expect(row('ORB-003'), findsOneWidget);
      // Folded is not filtered: the view still has its 17 issues.
      expect(find.text('Orbit · 17 issues'), findsOneWidget);
      expect(nav.memory.collapsedGroups['issues:ORB'], {'status:Todo'});
      // J and K move over what is on screen: from the last Backlog issue to the first In Progress one.
      nav.selection.select('ORB-010');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.pumpAndSettle();
      expect(nav.selection.current, 'ORB-001');

      // Away and back: still folded. Another pod's list is not.
      nav.go(const PodIssuesTarget('HAR'));
      await tester.pumpAndSettle();
      expect(row('HAR-004'), findsOneWidget); // Todo, in Harbor
      nav.back();
      await tester.pumpAndSettle();
      expect(row(todo.first.id), findsNothing);

      // A second click opens it.
      await tester.tap(groupHead('status:Todo'));
      await tester.pumpAndSettle();
      for (final i in todo) {
        expect(row(i.id), findsOneWidget, reason: i.id);
      }
      expect(tester.getRect(groupHead('status:In Progress')).top, below);
      expect(nav.memory.collapsedGroups['issues:ORB'], isEmpty);

      // In the workspace's Issues a pod's group folds with its projects' groups; a project's folds alone.
      nav.go(const WorkspaceIssuesTarget());
      await tester.pumpAndSettle();
      expect(groupHead('place:HAR/P-HAR-001'), findsOneWidget);
      expect(row('HAR-001'), findsOneWidget);
      await tester.tap(groupHead('place:HAR/P-HAR-001'));
      await tester.pumpAndSettle();
      expect(row('HAR-001'), findsNothing);
      expect(groupHead('place:HAR/P-HAR-001'), findsOneWidget);
      expect(row('ORB-018'), findsOneWidget);
      await tester.tap(groupHead('place:HAR/P-HAR-001'));
      await tester.pumpAndSettle();
      await tester.tap(groupHead('place:ORB'));
      await tester.pumpAndSettle();
      expect(row('HAR-001'), findsOneWidget);
      expect(groupHead('place:ORB'), findsOneWidget);
      expect(row('ORB-018'), findsNothing);
      expect(groupHead('place:ORB/P-ORB-001'), findsNothing);
      expect(groupHead('place:ORB/P-ORB-002'), findsNothing);
      expect(find.text('Workspace · 25 issues'), findsOneWidget);
    });

    testWidgets('the quick add at the top makes one of the pod\'s own issues, in Triage, and is ready for the next', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      final quickAdd = find.byKey(const ValueKey('issue-quick-add'));
      expect(quickAdd, findsOneWidget);
      expect(find.byKey(const ValueKey('triage-quick-add')), findsNothing);
      expect(within('issue-quick-add', find.text('New issue in Orbit')), findsOneWidget);
      // Above the rows, below the filters.
      expect(tester.getRect(quickAdd).top, greaterThan(tester.getRect(chip('Triage')).bottom - 1));
      expect(tester.getRect(quickAdd).bottom, lessThan(tester.getRect(groupHead('status:Triage')).top + 1));
      final input = within('issue-quick-add', find.byType(EditableText));
      await tester.tap(quickAdd);
      await tester.pump();
      await tester.enterText(input, 'Sync stalls on wake');
      await tester.pump();
      expect(within('issue-quick-add', find.text('to add')), findsOneWidget);
      expect(within('issue-quick-add', find.text('New issue in Orbit')), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntil(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Sync stalls on wake'));
      final made = c.workspace!.issues.values.firstWhere((i) => i.title == 'Sync stalls on wake');
      // ORB-020 was HAR-009's ID before it moved (it is in its aliases): IDs are not used twice.
      expect((made.id, made.podKey, made.projectId, made.status), ('ORB-021', 'ORB', null, 'Triage'));
      expect(made.path, 'Pods/ORB/Issues/ORB-021.md');
      expect(File('$ws/${made.path}').existsSync(), isTrue);
      // It is in the list, in the Triage group, selected; the chip and the sidebar count it.
      expect(row('ORB-021'), findsOneWidget);
      expect(tester.getRect(row('ORB-021')).top, lessThan(tester.getRect(groupHead('status:Backlog')).top));
      expect(nav.selection.current, 'ORB-021');
      expect(chipTexts(tester, 'Triage'), ['Triage', '2']);
      expect(within('group-status:Triage', find.text('2')), findsOneWidget);
      expect(find.text('Orbit · 18 issues'), findsOneWidget);
      expect(within('tile-badge-Issues', find.text('2')), findsOneWidget);
      // The row is empty again and still has the keyboard.
      expect(tester.widget<EditableText>(input).controller.text, '');
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      await tester.enterText(input, 'And on sleep');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntil(tester, () => c.workspace!.issues.values.any((i) => i.title == 'And on sleep'));
      expect(c.workspace!.issues.values.where((i) => i.podKey == 'ORB' && i.inTriage).map((i) => i.id), [
        'ORB-018',
        'ORB-021',
        'ORB-022',
      ]);
      // With the Triage filter on, the quick add is still there, and what it makes shows.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.tap(chip('Triage'));
      await tester.pumpAndSettle();
      expect(quickAdd, findsOneWidget);
      expect(find.byType(IssueRowView), findsNWidgets(3));
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('issue sections', () {
    testWidgets('the Description is edited in place: only that section is written; Esc puts it back', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const IssueTarget('ORB-007'));
      await tester.pumpAndSettle();
      final path = '$ws/${c.workspace!.issue('ORB-007')!.path}';
      final before = File(path).readAsStringSync();
      await tester.tap(find.byKey(const ValueKey('section-edit-Description')));
      await tester.pumpAndSettle();
      final editor = within('section-editor-Description', find.byType(EditableText));
      expect(editor, findsOneWidget);
      expect(tester.widget<EditableText>(editor).controller.text, 'Lint is needed.');
      // Esc: nothing written.
      await tester.enterText(editor, 'Not this.');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('section-editor-Description')), findsNothing);
      expect(File(path).readAsStringSync(), before);
      // ⌘↵ saves.
      await tester.tap(find.byKey(const ValueKey('section-edit-Description')));
      await tester.pumpAndSettle();
      await tester.enterText(editor, 'Drift goes unnoticed.\n\nLint finds it.');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await pumpUntil(tester, () => c.workspace!.issue('ORB-007')!.note.text.contains('Lint finds it.'));
      final after = File(path).readAsStringSync();
      expect(after, contains('## Description\nDrift goes unnoticed.\n\nLint finds it.\n\n## Scope\n'));
      expect(after.replaceAll(RegExp(r'updated: \S+'), ''), isNot(contains('Lint is needed.')));
      // Everything else is as it was.
      String rest(String s) =>
          s.replaceAll(RegExp(r'updated: \S+'), '').replaceAll(RegExp(r'## Description\n[\s\S]*?(?=## Scope)'), '');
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
    testWidgets('are not a pod\'s to set: no table in Settings; a milestone shows the status its issues give it', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3600));
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      expect(find.text('Project Statuses'), findsOneWidget);
      expect(find.text('Milestone Statuses'), findsNothing);
      expect(find.byKey(const ValueKey('add-milestone-status')), findsNothing);

      // M1: nothing started, so Planned; once an issue is In Progress, so is the milestone.
      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      Finder status(String s) =>
          find.descendant(of: find.byKey(const ValueKey('milestone-status')), matching: find.text(s));
      expect(status('Planned'), findsOneWidget);
      unawaited(c.apply(const SetProperty('ORB-011', 'status', 'In Progress')));
      await pumpUntil(tester, () => c.workspace!.issue('ORB-011')!.status == 'In Progress');
      expect(status('In Progress'), findsOneWidget);
      // Shown, not set: a click opens no picker.
      await tester.tap(find.byKey(const ValueKey('milestone-status')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('picker')), findsNothing);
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

  testWidgets('issues, milestones and project overviews offer Build with AI, and no prompt to write them', (
    tester,
  ) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-prompt')), findsOneWidget);
    expect(find.text('Write with AI'), findsNothing);
    nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-prompt')), findsOneWidget); // on its Issues tab
    await tester.tap(find.byKey(const ValueKey('tab-Overview')));
    await tester.pumpAndSettle();
    expect(find.text('Write with AI'), findsNothing);
    nav.go(const ProjectTarget('P-ORB-001'));
    nav.setTab('P-ORB-001', ProjectTab.overview);
    await tester.pumpAndSettle();
    expect(find.text('Write with AI'), findsNothing);
  });

  testWidgets('goldens: a pod\'s Issues, editing the Description, the foot of Settings', (tester) async {
    final (:c, :nav, :ws) = await boot(tester, fixedName: 'tks_golden_issues_view');
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    await golden('pod_issues_dark');
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('section-edit-Description')));
    await tester.pumpAndSettle();
    await golden('section_edit_dark');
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
