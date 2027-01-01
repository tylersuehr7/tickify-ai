import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/markdown/note_body.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/document_editor/embeds.dart';
import 'package:tickify_app/issues/issue_list.dart';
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

  test('issue-list embed targets: a milestone by ID or path, a project README, nothing else', () async {
    final w = await loadWorkspace(LocalFs(ws));
    String? show(String t, {String? from}) {
      final r = boardEmbedTarget(w, t, fromPath: from);
      return r == null ? null : '${r.project.id} ${r.milestone}';
    }

    expect(show('P-ORB-001-M1'), 'P-ORB-001 M1');
    expect(show('P-ORB-001-M1|M1'), 'P-ORB-001 M1');
    expect(show('Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M0'), 'P-ORB-001 M0');
    expect(show('Pods/ORB/Projects/P-ORB-001/README|P-ORB-001'), 'P-ORB-001 null');
    expect(show('ORB-001'), isNull); // an issue
    expect(show('Vision'), isNull); // a document
    expect(show('P-ORB-001-M9'), isNull); // no such milestone
    expect(show('Pods/ORB/Projects/P-ORB-001/Board.base#M1'), isNull); // format 1's board: gone
  });

  test('a milestone body leaves out the frontmatter, H1 and Project line', () async {
    final w = await loadWorkspace(LocalFs(ws));
    final body = noteBody(w.project('P-ORB-001')!.milestones['M0']!.note);
    expect(body, startsWith('## Description\n'));
    expect(body, isNot(contains('**Project:**')));
  });

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    c.clock = Clock.fixed(DateTime.utc(2026, 11, 15, 12)); // before the milestones' target dates: none is late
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

  /// Waits (in real time, since writes are real) until [done], then the frames it causes.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50)); // the test clock too: a write may wait on a timer
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened; last notice: ${c.notice.value?.text}');
  }

  const m0 = 'Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M0.md';
  String text(Finder f) => (f.evaluate().single.widget as TText).text;

  testWidgets('the milestone page is laid out as its project\'s: header, facts, tabs, the issue list, the path bar', (
    tester,
  ) async {
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M0'));
    final w = c.workspace!, p = w.project('P-ORB-001')!;
    // The header: the title, where it is (its project is a link), progress, the status its issues give it, the date.
    expect(find.text('M0 Foundations'), findsWidgets);
    expect(find.text('Orbit · '), findsOneWidget);
    final progress = milestoneProgress(w, p, 'M0');
    expect(text(find.byKey(const ValueKey('milestone-progress'))), '${progress.done}/${progress.total} done');
    expect(
      find.descendant(of: find.byKey(const ValueKey('milestone-status')), matching: find.text('In Progress')),
      findsOneWidget,
    );
    expect(find.text('Target 2026-12-01'), findsOneWidget);
    // It opens on its issues: the list every list is, with its filters and column heads; the path bar at the bottom.
    expect(find.byType(IssueList), findsOneWidget);
    expect(find.byType(ListToolbar), findsOneWidget);
    expect(find.byType(ListColumnHeads), findsOneWidget);
    expect(find.byKey(const ValueKey('filter-Triage')), findsOneWidget); // first of the chips
    expect(find.byKey(const ValueKey('filter-Ready')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('filter-Triage'))).right,
      lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('filter-Ready'))).left),
    );
    // The quick add is the list's first row, above the column heads.
    expect(find.byKey(const ValueKey('issue-quick-add')), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('issue-quick-add'))).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(ListColumnHeads)).top),
    );
    expect(find.byKey(const ValueKey('path-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-path')), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/milestone_dark.png'));

    // The project in the line under the title goes to it.
    await tester.tap(find.byKey(const ValueKey('milestone-project')));
    await tester.pumpAndSettle();
    expect(nav.current, const ProjectTarget('P-ORB-001'));
    nav.back();
    await tester.pumpAndSettle();

    // The tab shown sticks for this milestone.
    await tester.tap(find.byKey(const ValueKey('tab-Overview')));
    await tester.pumpAndSettle();
    expect(find.byType(IssueList), findsNothing);
    expect(find.byKey(const ValueKey('issue-quick-add')), findsNothing); // the list's, not the page's
    nav.go(const IssueTarget('ORB-001'));
    await tester.pumpAndSettle();
    nav.back();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('milestone-overview')), findsOneWidget);
  });

  testWidgets('the Issues tab\'s quick add: a title and Enter make an issue of the project in this milestone, in '
      'Backlog, and it is ready for the next', (tester) async {
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M1'));
    final quickAdd = find.byKey(const ValueKey('issue-quick-add'));
    final input = find.descendant(of: quickAdd, matching: find.byType(EditableText));
    EditableText field() => tester.widget<EditableText>(input);
    expect(quickAdd, findsOneWidget);
    // It says where the issue will be: the milestone, by its title.
    final title = c.workspace!.project('P-ORB-001')!.milestones['M1']!.title;
    expect(title, 'M1 Writers');
    expect(find.descendant(of: quickAdd, matching: find.text('New issue in $title')), findsOneWidget);
    final before = {...c.workspace!.issues.keys};
    // The workspace's notes (not the dot-files beside them: the lock taken to write).
    Map<String, String> notes() => {
      for (final f in Directory(ws).listSync(recursive: true).whereType<File>())
        if (!f.path.substring(ws.length).split('/').any((s) => s.startsWith('.')))
          f.path.substring(ws.length + 1): f.readAsStringSync(),
    };
    final others = notes();

    await tester.tap(quickAdd);
    await tester.pump();
    await tester.enterText(input, 'Round-trip the frontmatter');
    await tester.pump();
    expect(find.descendant(of: quickAdd, matching: find.text('to add')), findsOneWidget);
    expect(find.descendant(of: quickAdd, matching: find.text('New issue in $title')), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => c.workspace!.issues.length == before.length + 1);
    final made = c.workspace!.issues.values.singleWhere((i) => !before.contains(i.id));
    expect(
      (made.title, made.podKey, made.projectId, made.milestone, made.status),
      ('Round-trip the frontmatter', 'ORB', 'P-ORB-001', 'M1', 'Backlog'),
    );
    // One new file, with the project's issues; nothing else in the workspace changed.
    expect(made.path, 'Pods/ORB/Projects/P-ORB-001/Issues/${made.id}.md');
    final file = File('$ws/${made.path}').readAsStringSync();
    expect(file, contains('milestone: M1\n'));
    expect(file, contains('status: Backlog\n'));
    expect(notes()..remove(made.path), others);
    // It is in this milestone's list, selected; the row is empty again and keeps the keyboard for the next one.
    expect(find.byKey(ValueKey('row-${made.id}')), findsOneWidget);
    expect(nav.selection.current, made.id);
    expect(field().controller.text, '');
    expect(field().focusNode.hasFocus, isTrue);
    expect(find.descendant(of: quickAdd, matching: find.text('New issue in $title')), findsOneWidget);

    // A title of spaces makes nothing.
    await tester.enterText(input, '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(c.workspace!.issues.length, before.length + 1);

    // Another milestone's list has its own row, and not this issue.
    nav.go(const MilestoneTarget('P-ORB-001', 'M0'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: quickAdd, matching: find.text('New issue in M0 Foundations')), findsOneWidget);
    expect(find.byKey(ValueKey('row-${made.id}')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Overview: Description and Additional notes, each edited in place; only that section is written', (
    tester,
  ) async {
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M0'));
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Overview';
    await tester.tap(find.byKey(const ValueKey('tab-Overview')));
    await tester.pumpAndSettle();
    final overview = find.byKey(const ValueKey('milestone-overview'));
    expect(find.descendant(of: overview, matching: find.text('Description')), findsOneWidget);
    expect(find.descendant(of: overview, matching: find.text('Additional notes')), findsOneWidget);
    expect(find.descendant(of: overview, matching: find.text('The foundations milestone of Engine.')), findsOneWidget);
    expect(find.textContaining('Exit criteria'), findsNothing);
    expect(find.byKey(const ValueKey('embed-P-ORB-001-M0')), findsNothing);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/milestone_overview_dark.png'));

    final before = File('$ws/$m0').readAsStringSync();
    await tester.tap(find.byKey(const ValueKey('section-edit-Description')));
    await tester.pumpAndSettle();
    final editor = find.descendant(
      of: find.byKey(const ValueKey('section-editor-Description')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(editor).controller.text, 'The foundations milestone of Engine.');
    await tester.enterText(editor, 'Lay the **foundations**.\n\n- parser\n- writer');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => c.workspace!.notes[m0]!.text.contains('- writer'));
    expect(
      File('$ws/$m0').readAsStringSync(),
      // That section, and `updated` (today, on the test clock); the rest byte for byte.
      before
          .replaceFirst('updated: 2026-11-10', 'updated: 2026-11-15T12:00:00+00:00')
          .replaceFirst('The foundations milestone of Engine.', 'Lay the **foundations**.\n\n- parser\n- writer'),
    );
    expect(find.byKey(const ValueKey('section-editor-Description')), findsNothing);
    expect(find.descendant(of: overview, matching: find.textContaining('parser', findRichText: true)), findsWidgets);

    // A heading that would split the section is refused, and nothing is written.
    final saved = File('$ws/$m0').readAsStringSync();
    await tester.tap(find.byKey(const ValueKey('section-edit-Additional notes')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('section-editor-Additional notes')),
        matching: find.byType(EditableText),
      ),
      '## Another section',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(c.notice.value?.error, isTrue);
    expect(File('$ws/$m0').readAsStringSync(), saved);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a note from before format 2 reads its Goal as the Description; an empty section says what goes there', (
    tester,
  ) async {
    final f = File('$ws/$m0');
    final head = f.readAsStringSync().split('## Description').first;
    f.writeAsStringSync('$head## Goal\nShip the base.\n\n## Exit criteria\n- [ ] All Done.\n\n## Summary\n');
    final nav = await pumpShell(tester, const MilestoneTarget('P-ORB-001', 'M0'));
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Overview';
    await tester.tap(find.byKey(const ValueKey('tab-Overview')));
    await tester.pumpAndSettle();
    expect(find.text('Ship the base.'), findsOneWidget);
    expect(find.text('Goal'), findsNothing);
    expect(find.textContaining('Exit criteria'), findsNothing);
    expect(find.textContaining('All Done.'), findsNothing);
    expect(find.text('Add notes: decisions, constraints, what it leaves out…'), findsOneWidget);
  });

  testWidgets('an embedded milestone in an issue body renders as its issues in work order; Open goes to it', (
    tester,
  ) async {
    final f = File('$ws/Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md');
    f.writeAsStringSync(
      f.readAsStringSync().replaceFirst('## Log', 'See ![[P-ORB-001-M1]] for the next step.\n\n## Log'),
    );
    final nav = await pumpShell(tester, const IssueTarget('ORB-008'));
    final embed = find.byKey(const ValueKey('embed-P-ORB-001-M1'));
    expect(embed, findsOneWidget);
    final ids = [
      for (final e in find.descendant(of: embed, matching: find.textContaining(RegExp(r'^ORB-\d+$'))).evaluate())
        (e.widget as Text).data!,
    ];
    final project = c.workspace!.project('P-ORB-001')!;
    expect(ids, contains('ORB-011'));
    expect(ids, [for (final i in c.workspace!.index.workOrder(project, milestone: 'M1')) i.id]);
    expect(find.text('See '), findsOneWidget); // text around the embed is kept, as its own paragraphs
    expect(find.textContaining('for the next step.'), findsOneWidget);
    await tester.tap(find.descendant(of: embed, matching: find.text('Open')));
    await tester.pumpAndSettle();
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M1'));
  });
}
