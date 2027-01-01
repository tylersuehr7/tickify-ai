import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/application/settings.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_app/shell/sidebar.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// Settings in the sidebar, backgrounds, templates, a pod's Issues (its header, columns and grouping, with the Triage
/// filter), closed issues, and the project header.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<({WorkspaceRepository c, Nav nav, String ws, AppSettings settings})> boot(
    WidgetTester tester, {
    AppSettings? settings,
    Brightness? brightness = Brightness.dark,
    Size size = const Size(1600, 1100),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture();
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
    final s = settings ?? AppSettings();
    await tester.pumpWidget(
      TickifyApp(
        brightness: brightness,
        settings: s,
        home: Shell(
          repository: c,
          nav: nav,
          main: mainViews(c, nav, () => Home(repository: c, nav: nav)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (c: c, nav: nav, ws: ws, settings: s);
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      // Advance the fake clock too: a write that waits on the workspace lock does so with a timer in the test zone.
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened');
  }

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
  ThemeTokens tokens(WidgetTester tester) => TickifyTheme.of(tester.element(find.byKey(const ValueKey('canvas'))));

  group('settings', () {
    testWidgets('Problems then Settings sit at the sidebar\'s foot, beside ?; each is marked while open', (
      tester,
    ) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      final list = find.byKey(const ValueKey('sidebar-list'));
      expect(find.descendant(of: list, matching: find.text('Settings')), findsNothing); // no longer rows
      expect(find.descendant(of: list, matching: find.text('Problems')), findsNothing);
      final gear = tester.getRect(find.byKey(const ValueKey('sidebar-settings')));
      final problems = tester.getRect(find.byKey(const ValueKey('sidebar-problems')));
      final help = tester.getRect(find.byKey(const ValueKey('sidebar-shortcuts')));
      expect(gear.center.dy, closeTo(help.center.dy, 1));
      expect(gear.left, greaterThan(problems.right - 1)); // Problems first
      expect(gear.top, greaterThan(tester.getRect(list).bottom - 1)); // below the rows
      // As close to the left edge as ? is to the right one.
      final sidebar = tester.getRect(find.byType(Sidebar));
      expect(problems.left - sidebar.left, closeTo(sidebar.right - help.right, 4.5));
      await tester.tap(find.byKey(const ValueKey('sidebar-settings')));
      await tester.pumpAndSettle();
      expect(nav.current, const SettingsTarget());
      expect(find.byKey(const ValueKey('settings')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sidebar-problems')));
      await tester.pumpAndSettle();
      expect(nav.current, const ProblemsTarget());
    });

    testWidgets('Problems is quiet while the workspace reads clean, a red pill with the count when it does not', (
      tester,
    ) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await tester.runAsync(() => c.problemsReady);
      await tester.pumpAndSettle();
      final n = c.problems!.length;
      final pill = find.byKey(const ValueKey('sidebar-problems'));
      if (n > 0) {
        expect(find.descendant(of: pill, matching: find.text('$n ${n == 1 ? 'problem' : 'problems'}')), findsOneWidget);
      }
      // Make one more: a bad priority. The pill grows its count.
      final f = Directory(ws)
          .listSync(recursive: true)
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('/ORB-018.md'));
      await tester.runAsync(() async {
        f.writeAsStringSync(f.readAsStringSync().replaceFirst(RegExp(r'priority: \d'), 'priority: 9'));
        await c.reload();
        await c.problemsReady;
      });
      await tester.pumpAndSettle();
      final m = c.problems!.length;
      expect(m, greaterThan(n));
      expect(find.descendant(of: pill, matching: find.text('$m problems')), findsOneWidget);
      await expectLater(
        find.byKey(const ValueKey('sidebar-foot')),
        matchesGoldenFile('goldens/sidebar_problems_dark.png'),
      );
    });

    testWidgets('a background re-tints the frame, canvas and panels in dark and light, and is saved', (tester) async {
      final file = '${Directory.systemTemp.createTempSync('tks_bg_').path}/appearance.json';
      temps.add(File(file).parent.path);
      final s = AppSettings(file: file)..mode = AppearanceMode.dark;
      final (:c, :nav, :ws, :settings) = await boot(tester, settings: s, brightness: null);
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      final before = tokens(tester);
      expect(before.chrome, ThemeTokens.dark.chrome); // Lavender: the theme's own
      await tester.tap(find.byKey(const ValueKey('background-forest')));
      await tester.pumpAndSettle();
      final dark = tokens(tester);
      expect(dark.chrome, isNot(before.chrome));
      expect(HSLColor.fromColor(dark.chrome).hue, closeTo(HSLColor.fromColor(const Color(0xFF3A8B66)).hue, 6));
      // The steps stay: the frame darker than the canvas, the canvas darker than panels; text untouched.
      final l = [dark.chrome, dark.bg, dark.surface].map((c) => HSLColor.fromColor(c).lightness).toList();
      expect(l[0] < l[1] && l[1] < l[2], isTrue);
      expect(dark.text, before.text);
      settings.mode = AppearanceMode.light;
      await tester.pumpAndSettle();
      final light = tokens(tester);
      expect(light.bg, const Color(0xFFFFFFFF));
      expect(HSLColor.fromColor(light.chrome).lightness, greaterThan(.85));
      expect(AppSettings(file: file).background.id, 'forest');
    });
  });

  group('templates', () {
    testWidgets('a document template is made in Settings, opens for writing, and starts new documents', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(
        tester,
        size: const Size(1600, 3200),
      ); // tall: Settings' Templates are built
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      await tester.enterText(field('add-template'), 'Design review');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      const tpl = '.templates/Documents/Design review.md';
      await until(tester, () => nav.current == const DocTarget(tpl));
      expect(File('$ws/$tpl').existsSync(), isTrue);
      expect(find.byKey(const ValueKey('template-hint')), findsOneWidget);

      // Write the template the way a user would: replace its body.
      // After an edit made through the UI (on the test clock), later edits stay on that clock: awaiting one from real
      // time (runAsync) would wait on the first one's work forever.
      unawaited(c.apply(const WriteBody(tpl, '\n# {{title}}\n\n## Options\n\n## Decision\n')));
      await until(
        tester,
        () => c.workspace!.notes[tpl]!.text.contains('## Decision'),
      ); // in the snapshot, not just on disk
      // In the pod's Library, its menus start one from a template (the dialog, in that folder).
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-Pods/ORB/Library/Vision.md')), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-new-from-template-in')));
      await tester.pumpAndSettle();
      expect(find.text('Blank document'), findsOneWidget);
      expect(find.text('Orbit · Library'), findsOneWidget); // where it goes
      await tester.tap(find.byKey(const ValueKey('doc-template')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.text('Design review')));
      await tester.pumpAndSettle();
      expect(find.text('Template: Design review'), findsOneWidget);
      await tester.enterText(field('doc-title'), 'Cache layer');
      await tester.tap(find.text('Create document'));
      await until(tester, () => c.workspace!.notes.containsKey('Pods/ORB/Library/Cache layer.md'));
      expect(
        File('$ws/Pods/ORB/Library/Cache layer.md').readAsStringSync(),
        endsWith('\n# Cache layer\n\n## Options\n\n## Decision\n'),
      );
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a template is renamed and deleted from Settings', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(
        tester,
        size: const Size(1600, 3200),
      ); // tall: Settings' Templates are built
      await tester.runAsync(() => c.apply(const CreateTemplate('document', name: 'RFC')));
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      const tpl = '.templates/Documents/RFC.md';
      expect(find.byKey(const ValueKey('template-$tpl')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('template-rename-$tpl')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('template-rename-$tpl')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        'Proposal',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      const renamed = '.templates/Documents/Proposal.md';
      await until(tester, () => c.workspace!.notes.containsKey(renamed));
      await tester.tap(find.byKey(const ValueKey('template-delete-$renamed')));
      await until(tester, () => !c.workspace!.notes.containsKey(renamed));
      expect(File('$ws/$renamed').existsSync(), isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the project overview template is customized in Settings and shapes new projects; Reset goes back', (
      tester,
    ) async {
      final (:c, :nav, :ws, :settings) = await boot(
        tester,
        size: const Size(1600, 4000),
      ); // tall: Settings' Templates are built, and on screen below the Issues section
      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      expect(find.text('The built-in requirements outline'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('template-project-edit')));
      const tpl = '.templates/Project.md';
      await until(tester, () => nav.current == const DocTarget(tpl));
      expect(File('$ws/$tpl').readAsStringSync(), contains('{{id}} {{title}}'));
      unawaited(c.apply(const WriteBody(tpl, '# {{id}} {{title}}\n\n## Bet\n')));
      await until(tester, () => c.workspace!.notes[tpl]!.text.contains('## Bet')); // in the snapshot, not just on disk
      unawaited(c.apply(const CreateProject('ORB', 'Search')));
      await until(tester, () => c.workspace!.projects.containsKey('P-ORB-003'));
      expect(
        File('$ws/Pods/ORB/Projects/P-ORB-003/README.md').readAsStringSync(),
        endsWith('# P-ORB-003 Search\n\n## Bet\n'),
      );

      nav.go(const SettingsTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      expect(find.text('Customized · .templates/Project.md'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('template-project-reset')));
      await until(tester, () => !c.workspace!.notes.containsKey(tpl));
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('a pod\'s Issues', () {
    testWidgets(
      'the header is Issues over "<pod> · N issues", like Projects and Library; N follows the Triage filter; rows '
      'have column headings',
      (tester) async {
        final (:c, :nav, :ws, :settings) = await boot(tester);
        nav.go(const PodIssuesTarget('ORB'));
        await tester.pumpAndSettle();
        final open = c.workspace!.issues.values.where((i) => i.podKey == 'ORB' && !closedStatuses.contains(i.status));
        final n = open.where((i) => i.inTriage).length;
        expect(n, 1); // ORB-018: Triage is a status, and ORB-019 (no project, Todo) is not in it
        expect(open, hasLength(17));
        final header = find.byType(PageHeader);
        expect(find.descendant(of: header, matching: find.text('Issues')), findsOneWidget);
        expect(find.descendant(of: header, matching: find.text('Triage')), findsNothing); // not a page any more
        expect(find.descendant(of: header, matching: find.text('Orbit · 17 issues')), findsOneWidget);
        // Triage is a filter of the list: with it on, the line under the title counts what is in Triage.
        await tester.tap(find.byKey(const ValueKey('filter-Triage')));
        await tester.pumpAndSettle();
        expect(find.descendant(of: header, matching: find.text('Issues')), findsOneWidget);
        expect(find.text('Orbit · 1 issue'), findsOneWidget);
        expect(find.text('Orbit · Triage'), findsNothing);
        final heads = find.byKey(const ValueKey('issue-columns'));
        for (final h in ['ID', 'Title', 'Status', 'Milestone', 'Criteria']) {
          expect(
            find.descendant(of: heads, matching: find.text(h)),
            findsOneWidget,
            reason: h,
          );
        }
      },
    );

    testWidgets('is grouped by status at first, with the Triage filter on too; Group is a dropdown of every grouping', (
      tester,
    ) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      expect(find.text('Group: Status'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filter-Triage')));
      await tester.pumpAndSettle();
      expect(find.text('Group: Status'), findsOneWidget);
      expect(find.byKey(const ValueKey('group-status:Triage')), findsOneWidget);
      await tester.tap(find.text('Group: Status'));
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('menu-Group'));
      for (final g in GroupBy.values) {
        expect(
          find.descendant(of: menu, matching: find.text(groupLabel(g))),
          // Pod, and Pod and project, are for the list over the whole workspace.
          g == GroupBy.pod || g == GroupBy.place ? findsNothing : findsOneWidget,
          reason: '$g',
        );
      }
      await tester.tap(find.byKey(const ValueKey('option-None')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-Group')), findsNothing);
      expect(find.text('Group: None'), findsOneWidget);
      expect(find.byKey(const ValueKey('group-status:Triage')), findsNothing); // one flat list
      expect(find.byKey(const ValueKey('row-ORB-018')), findsOneWidget);
      await tester.tap(find.text('Group: None'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('option-Priority')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-Group')), findsNothing);
      expect(find.text('Group: Priority'), findsOneWidget);
      // Esc closes it without choosing.
      await tester.tap(find.text('Group: Priority'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('menu-Group')), findsNothing);
      expect(nav.current, const PodIssuesTarget('ORB'));

      // The workspace's Issues starts by pod and project, and its menu has every grouping.
      nav.go(const AllIssuesTarget());
      await tester.pumpAndSettle();
      expect(find.text('Group: Pod and project'), findsOneWidget);
      await tester.tap(find.text('Group: Pod and project'));
      await tester.pumpAndSettle();
      for (final g in GroupBy.values) {
        expect(
          find.descendant(of: menu, matching: find.text(groupLabel(g))),
          findsOneWidget,
          reason: '$g',
        );
      }
    });
  });

  group('closed issues', () {
    testWidgets('a list hides Done and Canceled, says how many, and the label or the chip shows them', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      nav.openProject('P-ORB-001', tab: ProjectTab.issues);
      await tester.pumpAndSettle();
      final issues = c.workspace!.issues.values.where((i) => i.projectId == 'P-ORB-001');
      final done = issues.where((i) => i.status == 'Done').toList();
      expect(done, isNotEmpty);
      for (final i in done) {
        expect(find.byKey(ValueKey('row-${i.id}')), findsNothing, reason: i.id);
      }
      final canceled = issues.where((i) => i.status == 'Canceled').length;
      final label = [if (done.isNotEmpty) '${done.length} Done', if (canceled > 0) '$canceled Canceled'].join(' · ');
      final footer = find.byKey(const ValueKey('closed-footer'));
      expect(find.descendant(of: footer, matching: find.textContaining('$label not shown')), findsOneWidget);

      await tester.tap(footer);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('row-${done.first.id}')), findsOneWidget);
      expect(find.descendant(of: footer, matching: find.textContaining('shown · ')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('filter-Show closed'))); // the chip does the same
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('row-${done.first.id}')), findsNothing);
    });

    testWidgets('the board still shows every column, Done included', (tester) async {
      // Wide: the board builds the columns in view, and Done is the sixth of seven (Triage is the first).
      final (:c, :nav, :ws, :settings) = await boot(tester, size: const Size(2600, 1100));
      nav.openProject('P-ORB-001', tab: ProjectTab.issues);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('segment-Board')));
      await tester.pumpAndSettle();
      final done = c.workspace!.issues.values.firstWhere((i) => i.projectId == 'P-ORB-001' && i.status == 'Done');
      expect(find.byKey(ValueKey('card-${done.id}')), findsOneWidget);
      expect(find.byKey(const ValueKey('closed-footer')), findsNothing);
    });
  });

  group('projects', () {
    testWidgets('the selected status filter is in the accent', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      nav.go(const PodProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      final accent = tokens(tester).accent;
      final all = tester.widget<Text>(
        find.descendant(of: find.byKey(const ValueKey('segment-All')), matching: find.byType(Text)),
      );
      expect(all.style?.color, accent);
      final active = tester.widget<Text>(
        find.descendant(of: find.byKey(const ValueKey('segment-Active')), matching: find.byType(Text)),
      );
      expect(active.style?.color, isNot(accent));
    });

    testWidgets('the project header: the title over "<pod> · <id>" at the left, status over target date at the right', (
      tester,
    ) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      final facts = tester.getRect(find.byKey(const ValueKey('project-facts')));
      final status = tester.getRect(find.byKey(const ValueKey('project-status')));
      final target = tester.getRect(find.byKey(const ValueKey('project-target')));
      final title = tester.getRect(find.text('Engine'));
      expect(facts.left, greaterThan(title.right));
      expect(status.right, closeTo(target.right, 1)); // right-aligned, one above the other
      final canvas = tester.getRect(find.byKey(const ValueKey('canvas')));
      expect(canvas.right - facts.right, lessThan(40)); // at the page's right edge
      expect(target.top, greaterThan(status.bottom - 1)); // under it
      expect(find.text('Orbit · P-ORB-001'), findsOneWidget);
    });
  });

  testWidgets('goldens: Triage (the filter), the Group menu, the project header, Settings with templates and a '
      'background', (tester) async {
    final (:c, :nav, :ws, :settings) = await boot(tester);
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    // Triage is a filter of a pod's Issues now: the picture is the list with it on.
    nav.go(const PodIssuesTarget('ORB'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter-Triage')));
    await tester.pumpAndSettle();
    await golden('issues_triage_filter_dark');
    await tester.tap(find.text('Group: Status'));
    await tester.pumpAndSettle();
    await golden('group_menu_dark');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    nav.go(const ProjectTarget('P-ORB-001'));
    await tester.pumpAndSettle();
    await golden('project_header_dark');
    await tester.runAsync(() => c.apply(const CreateTemplate('document', name: 'RFC')));
    settings.background = backgroundPresets.firstWhere((b) => b.id == 'ocean');
    nav.go(const SettingsTarget());
    await tester.pumpAndSettle();
    await golden('settings_templates_dark');
  });
}
