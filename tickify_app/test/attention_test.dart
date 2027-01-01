import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// Needs attention, AI prompts, the path bar, the Triage filter, Settings' tables (issue and project statuses
/// and labels, the issue template), alignment, and the app icon.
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
    final ws = copyFixture(fixedName: fixedName); // goldens draw the path: a fixed one for them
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

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
  Finder within(String key, Finder f) => find.descendant(of: find.byKey(ValueKey(key)), matching: f);

  group('needs attention', () {
    testWidgets('a sidebar tile with the In Review count opens every In Review issue, grouped by project', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      final review = c.workspace!.issues.values.where((i) => i.status == 'In Review').toList();
      expect(review, isNotEmpty);
      // The last of the five tiles: a glyph (its name shows under the pointer), with the count as its badge.
      final row = find.byKey(const ValueKey('sidebar-4'));
      expect(sidebarEntries(c.workspace!)[4].target, const NeedsAttentionTarget());
      expect(sidebarEntries(c.workspace!).where((e) => e.tile).length, 5);
      expect(
        tester.widget<TTooltip>(find.descendant(of: row, matching: find.byType(TTooltip))).message,
        'Needs attention · ${review.length} in review',
      );
      final badge = find.descendant(of: row, matching: find.byKey(const ValueKey('tile-badge-Needs attention')));
      expect(find.descendant(of: badge, matching: find.text('${review.length}')), findsOneWidget);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(nav.current, const NeedsAttentionTarget());
      expect(find.text('${review.length} in review · finished, waiting on you'), findsOneWidget);
      for (final i in review) {
        expect(find.byKey(ValueKey('row-${i.id}')), findsOneWidget, reason: i.id);
      }
      final others = c.workspace!.issues.values.where((i) => i.status != 'In Review');
      expect(find.byKey(ValueKey('row-${others.first.id}')), findsNothing);
      expect(find.text('Group: Project'), findsOneWidget);
      final p = c.workspace!.project(review.firstWhere((i) => i.projectId != null).projectId!)!;
      expect(find.text('${p.id} ${p.title}'), findsWidgets); // a group heading
    });

    testWidgets('with nothing in review it says so', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final i in c.workspace!.issues.values.where((i) => i.status == 'In Review').toList()) {
        unawaited(c.apply(SetProperty(i.id, 'status', 'Done')));
        await until(tester, () => c.workspace!.issue(i.id)!.status == 'Done');
      }
      nav.go(const NeedsAttentionTarget());
      await tester.pumpAndSettle();
      expect(find.text('Nothing waiting on you'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('AI prompts', () {
    testWidgets('an issue\'s AI prompt shows the prompt, and Copy puts it on the clipboard', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      nav.go(const IssueTarget('ORB-011'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-prompt')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('prompt')), findsOneWidget);
      final text = (tester.widget(within('prompt-text', find.byType(Text))) as Text).data!;
      expect(text, startsWith('You are working on ORB-011'));
      expect(text, contains('${c.root}/'));
      await tester.tap(find.byKey(const ValueKey('copy-prompt')));
      await tester.pumpAndSettle();
      expect(copied, text);
      expect(find.byKey(const ValueKey('prompt')), findsNothing);
      expect(find.textContaining('Copied the prompt for ORB-011'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a milestone has one too, and the palette offers the selected issue\'s', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ai-prompt')));
      await tester.pumpAndSettle();
      final text = (tester.widget(within('prompt-text', find.byType(Text))) as Text).data!;
      expect(text, contains('milestone M1 Writers of P-ORB-001'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('prompt')), findsNothing);

      nav.go(const IssueTarget('ORB-003'));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build ORB-003 with AI'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('prompt')), findsOneWidget);
    });
  });

  group('path bar', () {
    testWidgets('issues, project overviews and documents show their path at the bottom; editors their save state', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      Future<void> at(NavTarget t) async {
        nav.go(t);
        await tester.pumpAndSettle();
      }

      // The crumbs and their separators, in order, as one string.
      String crumbsText() => tester
          .widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('path-crumbs')), matching: find.byType(Text)))
          .map((t) => t.data ?? t.textSpan!.toPlainText())
          .join();

      final canvas = tester.getRect(find.byKey(const ValueKey('canvas')));
      await at(const IssueTarget('ORB-003'));
      final bar = tester.getRect(find.byKey(const ValueKey('path-bar')));
      expect(canvas.bottom - bar.bottom, lessThan(4)); // at the bottom
      expect(find.byKey(const ValueKey('save-status')), findsNothing); // an issue's edits are written at once
      expect(find.text('Open in Obsidian'), findsNothing); // the app is where you work on it

      await at(const DocTarget('Pods/ORB/Library/Vision.md'));
      expect(find.byKey(const ValueKey('path-bar')), findsOneWidget);
      expect(within('path-bar', find.text('Saved')), findsOneWidget);
      final crumbs = crumbsText();
      expect(crumbs, 'Pods  ›  ORB  ›  Library  ›  Vision'); // as on disk: IDs, not names
      expect(find.byKey(const ValueKey('copy-path')), findsOneWidget);

      nav.openProject('P-ORB-001');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('path-bar')), findsOneWidget);
      expect(crumbsText(), 'Pods  ›  ORB  ›  Projects  ›  P-ORB-001  ›  README'); // its Overview: that file

      // Every view has one, with the copy button: the views about the whole workspace show its folder.
      for (final (target, path) in <(NavTarget, String?)>[
        (const WorkspaceTarget(), null),
        (const NeedsAttentionTarget(), null),
        (const SettingsTarget(), null),
        // The workspace's Issues is over all of it: its folder, then the view. Triage is no view of its own.
        (const AllIssuesTarget(), '${ws.split('/').last}  ›  Issues'),
        (const PodIssuesTarget('ORB'), 'Pods  ›  ORB  ›  Issues'),
        (const PodProjectsTarget('ORB'), 'Pods  ›  ORB  ›  Projects'),
        (const LibraryTarget(), 'Library'),
        (const LibraryTarget('ORB'), 'Pods  ›  ORB  ›  Library'),
      ]) {
        await at(target);
        expect(find.byKey(const ValueKey('path-bar')), findsOneWidget, reason: '$target');
        expect(find.byKey(const ValueKey('copy-path')), findsOneWidget, reason: '$target');
        expect(crumbsText(), path ?? ws.split('/').last, reason: '$target');
      }
    });
  });

  group('triage', () {
    testWidgets('with the Triage filter on, only issues in the Triage status are listed, with or without a project', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      // ORB-018 (no project) is in Triage; ORB-019 (no project, Todo) is not; ORB-008 (in a project) is put in it.
      unawaited(c.apply(const SetProperty('ORB-008', 'status', 'Triage')));
      await until(tester, () => c.workspace!.issue('ORB-008')!.status == 'Triage');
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
  });

  group('settings', () {
    Future<void> openSettings(WidgetTester tester, Nav nav, {String pod = 'Orbit'}) async {
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('pick-${pod == 'Orbit' ? 'ORB' : 'HAR'}')));
      await tester.pumpAndSettle();
    }

    testWidgets('Issue Statuses, Issue Labels, Project Statuses, Project Labels, Templates', (tester) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3200));
      await openSettings(tester, nav);
      for (final f in ['Issue Statuses', 'Issue Labels', 'Project Statuses', 'Project Labels', 'Templates']) {
        expect(find.text(f), findsOneWidget, reason: f);
      }
      for (final s in defaultProjectStatuses) {
        expect(find.byKey(ValueKey('pstatus-$s')), findsOneWidget, reason: s);
      }
      // Labels are a table with the add field last; no project labels yet: the illustration.
      expect(find.byKey(const ValueKey('label-app')), findsOneWidget);
      expect(find.byKey(const ValueKey('plabel-empty')), findsOneWidget);
      expect(find.text('No project labels yet'), findsOneWidget);
      final lastLabel = tester.getRect(find.byKey(const ValueKey('label-docs')));
      final add = tester.getRect(find.byKey(const ValueKey('add-label')));
      expect(add.top, greaterThan(lastLabel.top));
    });

    testWidgets('rows line up at the right: counts end at the row\'s edge, actions just left of them', (tester) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3200));
      // A status of your own (it can be renamed and removed) beside the built-in ones (they can't).
      final statuses = c.workspace!.pods['ORB']!.statuses;
      unawaited(c.apply(SetPodList('ORB', 'statuses', [...statuses]..insert(statuses.indexOf('Done'), 'QA'))));
      await until(tester, () => c.workspace!.pods['ORB']!.statuses.contains('QA'));
      await openSettings(tester, nav);
      Rect count(String row) => tester.getRect(
        find.descendant(
          of: find.byKey(ValueKey(row)),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == 'unused' || RegExp(r'^\d+ (issue|project|document|label)').hasMatch(w.data ?? '')),
          ),
        ),
      );
      final rows = ['status-Backlog', 'status-Todo', 'status-QA', 'status-Done', 'pstatus-Live', 'dstatus-Draft'];
      for (final r in rows) {
        final edge = tester.getRect(find.byKey(ValueKey(r))).right - 12; // the row's padding
        expect(count(r).right, closeTo(edge, 1), reason: '$r: the count ends at the right edge');
      }
      final ups = {
        for (final s in ['Backlog', 'QA', 'Done', 'Canceled']) tester.getRect(find.byKey(ValueKey('up-$s'))).left,
      };
      expect(ups, hasLength(1), reason: 'the arrows sit at one x, built in or not');
      expect(
        tester.getRect(find.byKey(const ValueKey('remove-QA'))).right,
        lessThan(count('status-QA').left),
        reason: 'actions end just left of the count',
      );
      // Each template row's last action (Reset when customized, else Edit or Customize) ends at one x.
      double lastAction(String kind) {
        final reset = find.byKey(ValueKey('template-$kind-reset'));
        return tester.getRect(reset.evaluate().isEmpty ? find.byKey(ValueKey('template-$kind-edit')) : reset).right;
      }

      expect({lastAction('project'), lastAction('issue')}, hasLength(1), reason: 'template actions end at one x');
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('project statuses and labels are edited in Settings and used on the project', (tester) async {
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3200));
      await openSettings(tester, nav);
      await tester.enterText(field('add-project-label'), 'platform');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(tester, () => c.workspace!.pods['ORB']!.projectLabels.contains('platform'));
      await tester.enterText(field('add-project-status'), 'Paused');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(tester, () => c.workspace!.pods['ORB']!.projectStatuses.contains('Paused'));
      expect(
        c.workspace!.pods['ORB']!.projectStatuses.indexOf('Paused'),
        lessThan(c.workspace!.pods['ORB']!.projectStatuses.indexOf('Completed')),
      );

      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-labels-edit')));
      await tester.pumpAndSettle();
      await tester.tap(within('picker', find.text('platform')));
      await until(tester, () => c.workspace!.project('P-ORB-001')!.labels.contains('platform'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(within('project-labels', find.text('platform')), findsOneWidget);
      expect(File('$ws/Pods/ORB/Projects/P-ORB-001/README.md').readAsStringSync(), contains('labels:\n  - platform'));

      await tester.tap(find.byKey(const ValueKey('project-status')));
      await tester.pumpAndSettle();
      expect(within('picker', find.text('Paused')), findsOneWidget); // the pod's list
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('templates are customized in Settings and open for writing', (tester) async {
      // Tall enough for Templates, the last section, to be on screen (Settings has an Issues section above it now).
      final (:c, :nav, :ws) = await boot(tester, size: const Size(1600, 3800));
      await openSettings(tester, nav);
      // The project overview is still the built-in: Customize makes the workspace's copy and opens it.
      expect(find.text('The built-in requirements outline'), findsOneWidget);
      expect(File('$ws/.templates/Project.md').existsSync(), isFalse);
      await tester.tap(find.byKey(const ValueKey('template-project-edit')));
      await until(tester, () => nav.current == const DocTarget('.templates/Project.md'));
      expect(File('$ws/.templates/Project.md').readAsStringSync(), contains('# {{id}} {{title}}'));
      // The workspace already has its own issue template: Edit opens it.
      nav.back();
      await tester.pumpAndSettle();
      expect(find.text('The built-in issue: Why, criteria, Log'), findsNothing);
      expect(find.text('Customized · .templates/Issue.md'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('template-issue-edit')));
      await until(tester, () => nav.current == const DocTarget('.templates/Issue.md'));
      expect(File('$ws/.templates/Issue.md').readAsStringSync(), contains('## Acceptance criteria'));
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('details', () {
    testWidgets('the Group chip\'s chevron is centered on its text', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('group-by'));
      final text = tester.getRect(find.descendant(of: chip, matching: find.textContaining('Group:')));
      final chevron = tester.getRect(find.descendant(of: chip, matching: find.byType(TChevronDown)));
      expect(chevron.center.dy, closeTo(text.center.dy, 1));
    });

    testWidgets('a project\'s Library: Status over the icon; Version, Created, Updated over their values', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.openProject('P-ORB-001', tab: ProjectTab.library);
      await tester.pumpAndSettle();
      const doc = 'Pods/ORB/Projects/P-ORB-001/Library/Design.md';
      for (final (head, key) in [('Version', 'version'), ('Created', 'created'), ('Updated', 'updated')]) {
        expect(
          tester.getRect(find.text(head)).right,
          closeTo(tester.getRect(find.byKey(ValueKey('library-$key-$doc'))).right, 1),
          reason: head,
        );
      }
      final icon = find.descendant(
        of: find.byKey(const ValueKey('library-status-$doc')),
        matching: find.byType(StatusIcon),
      );
      expect(tester.getRect(find.text('Status')).left, closeTo(tester.getRect(icon).left, 1));
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-status-$doc')), matching: find.text('Draft')),
        findsOneWidget,
      );
      // After the name, not before it.
      expect(tester.getRect(icon).left, greaterThan(tester.getRect(find.text('Design')).right));
      expect(tester.getRect(find.text('Name')).left, closeTo(tester.getRect(find.text('Design')).left, 1));
    });

    testWidgets('a Library: Status over the status\'s icon; Version, Created, Updated over their values', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      const doc = 'Pods/ORB/Library/Vision.md';
      for (final (head, key) in [('Version', 'version'), ('Created', 'created'), ('Updated', 'updated')]) {
        expect(
          tester.getRect(find.text(head)).right,
          closeTo(tester.getRect(find.byKey(ValueKey('library-$key-$doc'))).right, 1),
          reason: head,
        );
      }
      final icon = find.descendant(
        of: find.byKey(const ValueKey('library-status-$doc')),
        matching: find.byType(StatusIcon),
      );
      expect(tester.getRect(find.text('Status')).left, closeTo(tester.getRect(icon).left, 1));
      expect(tester.getRect(find.text('Name')).left, closeTo(tester.getRect(find.text('Vision')).left, 1));
    });

    test('the app icon: every macOS size, from a 1024 master', () {
      const dir = 'macos/Runner/Assets.xcassets/AppIcon.appiconset';
      for (final s in [16, 32, 64, 128, 256, 512, 1024]) {
        final bytes = File('$dir/app_icon_$s.png').readAsBytesSync();
        final data = ByteData.sublistView(Uint8List.fromList(bytes));
        expect((data.getUint32(16), data.getUint32(20)), (s, s), reason: '$s'); // the PNG header's size
      }
    });
  });

  testWidgets('goldens: needs attention, the prompt, settings tables, the project labels', (tester) async {
    final (:c, :nav, :ws) = await boot(tester, fixedName: 'tks_golden_attention');
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    nav.go(const NeedsAttentionTarget());
    await tester.pumpAndSettle();
    await golden('needs_attention_dark');
    nav.go(const IssueTarget('ORB-011'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-prompt')));
    await tester.pumpAndSettle();
    await golden('ai_prompt_dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await golden('issue_path_bar_dark');
  });
}
