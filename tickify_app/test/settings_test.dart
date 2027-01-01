import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/application/settings.dart';
import 'package:tickify_app/application/version.dart';
import 'package:tickify_app/common/markdown/prose_style.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/easter_eggs/finishes.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// Settings (appearance, workflow, about) and making a plain folder a workspace; against real files.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });
  String temp([String prefix = 'tks_']) => Directory.systemTemp.createTempSync(prefix).path..let(temps.add);

  Future<({WorkspaceRepository c, Nav nav, String ws, AppSettings settings})> boot(
    WidgetTester tester, {
    String? workspace,
    AppSettings? settings,
  }) async {
    tester.view.physicalSize = const Size(1600, 2600); // tall: Settings is long, and its tables build lazily
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = workspace ?? copyFixture()
      ..let(temps.add);
    final c = WorkspaceRepository(supportDir: temp('tks_support_'))..userName = 'Tyler';
    await tester.runAsync(() async {
      await c.open(ws);
      // Lint runs in the background and adds the Problems count to the sidebar: wait, so goldens are stable.
      await c.problemsReady;
    });
    final nav = Nav();
    final s = settings ?? AppSettings();
    await tester.pumpWidget(
      TickifyApp(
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

  ThemeTokens tokens(WidgetTester tester) => TickifyTheme.of(tester.element(find.byKey(const ValueKey('canvas'))));

  Finder pickerInput() =>
      find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText));

  Future<void> openSettings(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings')), findsOneWidget);
  }

  group('opening Settings', () {
    testWidgets('Cmd+, the gear at the sidebar\'s foot and the palette all open it', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await openSettings(tester);
      expect(nav.current, const SettingsTarget());
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sidebar-settings'))); // the gear at the sidebar's foot
      await tester.pumpAndSettle();
      expect(nav.current, const SettingsTarget());
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byKey(const ValueKey('palette-commands')), matching: find.text('Settings')),
      );
      await tester.pumpAndSettle();
      expect(nav.current, const SettingsTarget());
    });
  });

  test('two windows keep their preferences in one file: each writes only what changed in it', () {
    final file = '${temp()}/appearance.json';
    final first = AppSettings(file: file), second = AppSettings(file: file);
    first.accent = accentPresets[1];
    second.sidebarCollapsed = true; // it still has the accent it started with
    final read = AppSettings(file: file);
    expect((read.accent.id, read.sidebarCollapsed), (accentPresets[1].id, true));
    // Back to a default takes its key out of the file, and leaves the other window's alone.
    first.mode = AppearanceMode.dark;
    second.sidebarCollapsed = false;
    final again = AppSettings(file: file);
    expect((again.accent.id, again.mode, again.sidebarCollapsed), (accentPresets[1].id, AppearanceMode.dark, false));
    expect(File(file).readAsStringSync(), isNot(contains('sidebar_collapsed')));
    // A damaged file is replaced by what this window has.
    File(file).writeAsStringSync('{not json');
    second.issuesShowProjects = false;
    final healed = AppSettings(file: file);
    expect((healed.issuesShowProjects, healed.accent.id), (false, accentPresets.first.id));
  });

  testWidgets('the sidebar folded away is a preference: ⌘\\ is kept for the next launch', (tester) async {
    final file = '${temp()}/appearance.json';
    final s = AppSettings(file: file);
    final (:c, :nav, :ws, settings: _) = await boot(tester, settings: s);
    await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
    await tester.pumpAndSettle();
    expect((nav.memory.sidebarCollapsed, s.sidebarCollapsed), (true, true));
    expect(AppSettings(file: file).sidebarCollapsed, isTrue);
    await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
    await tester.pumpAndSettle();
    expect((nav.memory.sidebarCollapsed, s.sidebarCollapsed), (false, false));
    expect(AppSettings(file: file).sidebarCollapsed, isFalse);
    await stopRepository(tester, c);
  });

  testWidgets('Library: which libraries it shows is chosen here, applies at once, and is saved', (tester) async {
    final file = '${temp()}/appearance.json';
    final s = AppSettings(file: file);
    expect((s.libraryShowsPods, s.libraryShowsProjects), (true, false)); // as the app first starts
    final (:c, :nav, :ws, settings: _) = await boot(tester, settings: s);
    await openSettings(tester);
    int inSidebar() => sidebarEntries(
      c.workspace!,
      now: c.clock.now(),
      libraryPods: nav.memory.libraryShowsPods,
      libraryProjects: nav.memory.libraryShowsProjects,
    ).firstWhere((e) => e.label == 'Library' && e.pod == null).count!;
    expect(inSidebar(), 1); // Orbit's Vision
    final projects = find.byKey(const ValueKey('settings-library-projects'));
    await tester.ensureVisible(projects);
    await tester.tap(find.descendant(of: projects, matching: find.byKey(const ValueKey('segment-Show'))));
    await tester.pumpAndSettle();
    expect((s.libraryShowsProjects, nav.memory.libraryShowsProjects), (true, true));
    expect(inSidebar(), 2); // and the Engine project's Design
    final pods = find.byKey(const ValueKey('settings-library-pods'));
    await tester.ensureVisible(pods); // Settings is longer than the window: the row above scrolled out
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: pods, matching: find.byKey(const ValueKey('segment-Hide'))));
    await tester.pumpAndSettle();
    expect((s.libraryShowsPods, nav.memory.libraryShowsPods), (false, false));
    expect(inSidebar(), 0); // the workspace's own alone
    // Read back by the next run.
    final next = AppSettings(file: file);
    expect((next.libraryShowsPods, next.libraryShowsProjects), (false, true));
    // The Library page follows.
    nav.go(const LibraryTarget());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-section-Pods/ORB/Library')), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Issues: what the workspace\'s Issues lists is chosen here, applies at once, and is saved', (
    tester,
  ) async {
    final file = '${temp()}/appearance.json';
    final s = AppSettings(file: file);
    expect((s.issuesShowPods, s.issuesShowProjects), (true, true)); // as the app first starts
    final (:c, :nav, :ws, settings: _) = await boot(tester, settings: s);
    // An issue in no pod: the workspace's Issues always lists those.
    await tester.runAsync(() => c.apply(const CreateIssue(noPodKey, 'Buy a domain')));
    await tester.pumpAndSettle();
    final all = c.workspace!.issues.values;
    bool open(Issue i) => !i.isClosed;
    final noPod = all.where((i) => i.podKey == noPodKey && open(i)).length;
    final own = all.where((i) => i.podKey != noPodKey && i.projectId == null && open(i)).length;
    expect(noPod, 1);
    expect(own, greaterThan(0));
    await openSettings(tester);
    expect(find.byKey(const ValueKey('section-Issues')), findsOneWidget);
    // What the sidebar's Issues tile counts: the open issues of those the list shows.
    int inSidebar() => sidebarEntries(
      c.workspace!,
      now: c.clock.now(),
      issuesPods: nav.memory.issuesShowPods,
      issuesProjects: nav.memory.issuesShowProjects,
    ).firstWhere((e) => e.label == 'Issues' && e.pod == null).count!;
    expect(inSidebar(), all.where(open).length); // every pod's and project's too
    Future<void> choose(String row, String option) async {
      final segmented = find.byKey(ValueKey(row));
      await tester.ensureVisible(segmented);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: segmented, matching: find.byKey(ValueKey('segment-$option'))));
      await tester.pumpAndSettle();
    }

    await choose('settings-issues-projects', 'Hide');
    expect((s.issuesShowProjects, nav.memory.issuesShowProjects), (false, false));
    expect((s.issuesShowPods, nav.memory.issuesShowPods), (true, true)); // each has its own
    expect(inSidebar(), noPod + own); // the pods' own issues, not their projects'
    // Read back by the next run.
    var next = AppSettings(file: file);
    expect((next.issuesShowPods, next.issuesShowProjects), (true, false));
    // The Issues page follows: a pod's group, no project's.
    nav.go(const WorkspaceIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-place:$noPodKey')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-place:ORB')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-place:ORB/P-ORB-001')), findsNothing);

    await openSettings(tester);
    await choose('settings-issues-pods', 'Hide');
    expect((s.issuesShowPods, nav.memory.issuesShowPods), (false, false));
    expect(inSidebar(), noPod); // the issues in no pod alone
    next = AppSettings(file: file);
    expect((next.issuesShowPods, next.issuesShowProjects), (false, false));
    nav.go(const WorkspaceIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-place:$noPodKey')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-place:ORB')), findsNothing);

    // And back: both shown again, the projects' issues under their pods'.
    await openSettings(tester);
    await choose('settings-issues-pods', 'Show');
    await choose('settings-issues-projects', 'Show');
    expect((s.issuesShowPods, nav.memory.issuesShowPods), (true, true));
    expect((s.issuesShowProjects, nav.memory.issuesShowProjects), (true, true));
    next = AppSettings(file: file);
    expect((next.issuesShowPods, next.issuesShowProjects), (true, true));
    expect(inSidebar(), all.where(open).length);
    nav.go(const WorkspaceIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-place:ORB')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-place:ORB/P-ORB-001')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  group('appearance', () {
    testWidgets('Light and Dark override the system; the choice is saved and read back', (tester) async {
      final file = '${temp()}/appearance.json';
      final s = AppSettings(file: file);
      await boot(tester, settings: s);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('theme-dark')));
      await tester.pumpAndSettle();
      expect(tokens(tester).brightness, Brightness.dark);
      await tester.tap(find.byKey(const ValueKey('theme-light')));
      await tester.pumpAndSettle();
      expect(tokens(tester).brightness, Brightness.light);
      expect(AppSettings(file: file).mode, AppearanceMode.light);
    });

    testWidgets('an accent re-tints the app (and its selection) at once, and is saved', (tester) async {
      final file = '${temp()}/appearance.json';
      await boot(tester, settings: AppSettings(file: file)..mode = AppearanceMode.dark);
      await openSettings(tester);
      final blue = accentPresets.firstWhere((a) => a.id == 'blue');
      expect(tokens(tester).accent, accentPresets.first.dark);
      await tester.tap(find.byKey(const ValueKey('accent-blue')));
      await tester.pumpAndSettle();
      expect(tokens(tester).accent, blue.dark);
      expect(tokens(tester).selected, blue.dark.withValues(alpha: .18));
      expect(find.text('Blue'), findsOneWidget);
      expect(AppSettings(file: file).accent.id, 'blue');
    });

    test('a damaged settings file means defaults', () {
      final file = '${temp()}/appearance.json';
      File(file).writeAsStringSync('{not json');
      final s = AppSettings(file: file);
      expect((s.mode, s.accent.id), (AppearanceMode.system, 'violet'));
    });
  });

  group('finishes (the secret)', () {
    testWidgets('hidden until the version is clicked five times; then a finish is a whole look, and saved', (
      tester,
    ) async {
      final file = '${temp()}/appearance.json';
      final s = AppSettings(file: file)..mode = AppearanceMode.dark;
      final (:c, :nav, ws: _, settings: _) = await boot(
        tester,
        settings: s,
        workspace: copyFixture(fixedName: 'tks_golden_finishes'), // Home shows the path: the same name every run
      );
      await openSettings(tester);
      Finder key(String k) => find.byKey(ValueKey(k));
      expect(key('finish-bumblebee'), findsNothing);
      await tester.ensureVisible(key('version')); // in About, at the foot of Settings
      await tester.pumpAndSettle();
      for (var k = 0; k < 4; k++) {
        await tester.tap(key('version'));
      }
      await tester.pumpAndSettle();
      expect(key('finish-bumblebee'), findsNothing); // four is not enough
      await tester.tap(key('version'));
      await tester.pumpAndSettle();
      expect(c.notice.value?.text, 'Turn it up: three finishes are now in Appearance');
      expect(key('finish-eruption'), findsOneWidget);
      expect(find.text("'82 Diver"), findsOneWidget);
      expect(AppSettings(file: file).finishesUnlocked, isTrue); // found for good

      final bumblebee = finishes.firstWhere((f) => f.id == 'bumblebee');
      await tester.ensureVisible(key('finish-bumblebee'));
      await tester.pumpAndSettle();
      await tester.tap(key('finish-bumblebee'));
      await tester.pumpAndSettle();
      expect(tokens(tester).accent, bumblebee.accentOn(Brightness.dark));
      expect(tokens(tester).onAccent, isNot(const Color(0xFFFFFFFF))); // ink on yellow, not white
      expect(key('finish-paint-bumblebee'), findsOneWidget); // the stripes on the frame
      expect(AppSettings(file: file).finish?.id, 'bumblebee');
      // Settings' own look of it, then the whole window in '82 Diver.
      tester.view.physicalSize = const Size(1600, 1000);
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('finish-bumblebee'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(TickifyApp), matchesGoldenFile('goldens/finish_settings_dark.png'));
      await tester.tap(key('finish-diver'));
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      await expectLater(find.byType(TickifyApp), matchesGoldenFile('goldens/finish_diver_dark.png'));
      s.mode = AppearanceMode.light;
      await tester.pumpAndSettle();
      await expectLater(find.byType(TickifyApp), matchesGoldenFile('goldens/finish_diver_light.png'));
      s.finish = bumblebee; // yellow tape on black, on a light frame: still reads
      await tester.pumpAndSettle();
      await expectLater(find.byType(TickifyApp), matchesGoldenFile('goldens/finish_bumblebee_light.png'));
      s.finish = finishes.firstWhere((f) => f.id == 'eruption');
      await tester.pumpAndSettle();
      await expectLater(find.byType(TickifyApp), matchesGoldenFile('goldens/finish_eruption_light.png'));

      // An accent (or a background) goes back to your own look.
      await openSettings(tester);
      await tester.ensureVisible(key('accent-blue'));
      await tester.pumpAndSettle();
      await tester.tap(key('accent-blue'));
      await tester.pumpAndSettle();
      expect(s.finish, isNull);
      expect(tokens(tester).accent, accentPresets.firstWhere((a) => a.id == 'blue').light);
      expect(AppSettings(file: file).finish, isNull);
    });

    test('text on the accent is white, or ink on a light one', () {
      expect(ThemeTokens.dark.onAccent, const Color(0xFFFFFFFF)); // violet
      expect(ThemeTokens.dark.withAccent(const Color(0xFFF5C33B)).onAccent, isNot(const Color(0xFFFFFFFF)));
      expect(ThemeTokens.dark.withAccent(const Color(0xFFE4E3DE)).onAccent, isNot(const Color(0xFFFFFFFF)));
      expect(ThemeTokens.light.withAccent(const Color(0xFFC21F2A)).onAccent, const Color(0xFFFFFFFF));
    });

    test('a finish without the secret found is not read back', () {
      final file = '${temp()}/appearance.json';
      File(file).writeAsStringSync('{"finish": "diver"}'); // not found yet
      expect(AppSettings(file: file).finish, isNull);
    });
  });

  group('editor', () {
    testWidgets(
      'sizes and line height change with − and +, show in the preview and in documents, are saved, and reset',
      (tester) async {
        final file = '${temp()}/appearance.json';
        final s = AppSettings(file: file)..mode = AppearanceMode.dark;
        final (:c, :nav, ws: _, settings: _) = await boot(tester, settings: s);
        await tester.runAsync(
          () => c.apply(const CreateDocument('Pods/ORB/Library', 'Plan', body: 'A paragraph to read.\n\n## Goals')),
        );
        await openSettings(tester);
        Finder key(String k) => find.byKey(ValueKey(k));
        String value(String id) => tester.widget<Text>(key('editor-$id-value')).data!;
        double sizeIn(Finder scope, String text) {
          final rich = tester.widgetList<RichText>(find.descendant(of: scope, matching: find.byType(RichText)));
          final span = rich.firstWhere((r) => r.text.toPlainText().startsWith(text)).text;
          double? size;
          span.visitChildren((s) {
            size ??= s.style?.fontSize;
            return size == null;
          });
          return size ?? span.style!.fontSize!;
        }

        expect(key('section-Editor'), findsOneWidget);
        expect(value('body'), '13');
        expect(tester.widget<TButton>(key('editor-reset')).onPressed, isNull); // nothing to reset yet
        await expectLater(key('section-Editor'), matchesGoldenFile('goldens/settings_editor_dark.png'));
        for (var k = 0; k < 3; k++) {
          await tester.tap(key('editor-body-plus'));
        }
        await tester.tap(key('editor-title-plus'));
        await tester.tap(key('editor-lineHeight-plus'));
        await tester.pumpAndSettle();
        expect((value('body'), value('title'), value('lineHeight')), ('16', '25', '1.5'));
        expect(sizeIn(key('editor-preview'), 'Ship the'), 16); // the preview is drawn with it
        expect(sizeIn(key('editor-preview'), 'Launch plan'), 25);
        // Saved, and read back.
        final saved = AppSettings(file: file).prose;
        expect((saved.body, saved.title, saved.lineHeight), (16.0, 25.0, 1.5));
        // A document is drawn with it.
        nav.go(const DocTarget('Pods/ORB/Library/Plan.md'));
        await tester.pumpAndSettle();
        expect(sizeIn(find.byKey(const ValueKey('doc')), 'A paragraph'), 16);
        expect(sizeIn(find.byKey(const ValueKey('doc')), 'Plan'), 25); // its title
        expect(sizeIn(find.byKey(const ValueKey('doc')), 'Goals'), 16); // ## is unchanged
        await openSettings(tester);
        await tester.tap(key('editor-reset'));
        await tester.pumpAndSettle();
        expect(s.prose, ProseStyle.standard);
        expect(value('body'), '13');
        expect(jsonDecode(File(file).readAsStringSync()), isNot(contains('editor'))); // the defaults are not written
      },
    );
  });

  group('workflow', () {
    testWidgets(
      'statuses: add one (before Done), rename it, move it, remove it; built-ins cannot be renamed or removed',
      (tester) async {
        final (:c, :nav, :ws, :settings) = await boot(tester);
        await openSettings(tester);
        final readme = File('$ws/Pods/HAR/README.md'); // the first pod (by name) is shown
        expect(find.byKey(const ValueKey('status-In Progress')), findsOneWidget);
        expect(find.text('Built in'), findsNWidgets(7)); // Triage too: every pod has it

        await tester.enterText(
          find.descendant(of: find.byKey(const ValueKey('add-status')), matching: find.byType(EditableText)),
          'QA',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await pumpUntil(tester, () => c.workspace!.pods['HAR']!.statuses.contains('QA'));
        expect(c.workspace!.pods['HAR']!.statuses, [
          'Triage',
          'Backlog',
          'Todo',
          'In Progress',
          'In Review',
          'QA',
          'Done',
          'Canceled',
        ]);
        expect(readme.readAsStringSync(), contains('  - QA\n'));

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('status-QA'))));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('rename-In Review')), findsNothing); // built in
        expect(find.byKey(const ValueKey('remove-In Review')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('up-QA')));
        await pumpUntil(tester, () => c.workspace!.pods['HAR']!.statuses.indexOf('QA') == 4);

        await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('status-QA'))));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('rename-QA')));
        await tester.pumpAndSettle();
        await tester.enterText(pickerInput(), 'Testing');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await pumpUntil(tester, () => c.workspace!.pods['HAR']!.statuses.contains('Testing'));

        await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('status-Testing'))));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('remove-Testing')));
        await pumpUntil(tester, () => !c.workspace!.pods['HAR']!.statuses.contains('Testing'));
        expect(c.workspace!.pods['HAR']!.statuses, [
          'Triage',
          'Backlog',
          'Todo',
          'In Progress',
          'In Review',
          'Done',
          'Canceled',
        ]);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('a status in use cannot be removed: it says how many issues use it', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await tester.runAsync(() async {
        await c.apply(
          const SetPodList('HAR', 'statuses', [
            'Triage',
            'Backlog',
            'Todo',
            'In Progress',
            'QA',
            'In Review',
            'Done',
            'Canceled',
          ]),
        );
        await c.apply(const SetProperty('HAR-001', 'status', 'QA'));
      });
      await openSettings(tester);
      expect(
        find.descendant(of: find.byKey(const ValueKey('status-QA')), matching: find.text('1 issue')),
        findsOneWidget,
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('status-QA'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('remove-QA')));
      await pumpUntil(tester, () => c.notice.value?.text.contains('1 issue is "QA"') ?? false);
      expect(c.workspace!.pods['HAR']!.statuses, contains('QA'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('labels: add, rename (issues follow), remove (from its issues); per pod', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pick-ORB')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('label-app')), findsOneWidget);

      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('add-label')), matching: find.byType(EditableText)),
        'perf',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntil(tester, () => c.workspace!.pods['ORB']!.labels.contains('perf'));

      await tester.tap(find.byKey(const ValueKey('rename-label-app')));
      await tester.pumpAndSettle();
      await tester.enterText(pickerInput(), 'ui');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpUntil(tester, () => c.workspace!.pods['ORB']!.labels.contains('ui'));
      expect(c.workspace!.issues.values.where((i) => i.labels.contains('app') && i.podKey == 'ORB'), isEmpty);
      final tagged = c.workspace!.issues.values.where((i) => i.labels.contains('ui')).length;
      expect(tagged, greaterThan(0));

      await tester.tap(find.byKey(const ValueKey('remove-label-ui')));
      await tester.pumpAndSettle();
      // Used: it asks first.
      final remove = 'Remove it from $tagged issue${tagged == 1 ? '' : 's'}';
      expect(find.text(remove), findsOneWidget);
      await tester.tap(find.text(remove));
      await pumpUntil(tester, () => !c.workspace!.pods['ORB']!.labels.contains('ui'));
      expect(c.workspace!.issues.values.where((i) => i.labels.contains('ui')), isEmpty);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('Workspace, last in the pod picker: the statuses and labels of the issues in no pod, kept in the '
        'workspace\'s README', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await tester.runAsync(() => c.apply(const CreateIssue(noPodKey, 'Buy a domain')));
      await openSettings(tester);
      final workflow = find.byKey(const ValueKey('section-Workflow'));
      expect(workflow, findsOneWidget);
      expect(find.byKey(const ValueKey('section-Pod')), findsNothing); // its name before
      final readme = File('$ws/README.md');
      final pods = {for (final k in c.workspace!.pods.keys) k: File('$ws/Pods/$k/README.md').readAsStringSync()};
      expect(readme.readAsStringSync(), isNot(contains('statuses:')));

      await tester.tap(find.byKey(const ValueKey('settings-pod')));
      await tester.pumpAndSettle();
      // The pods by name, then the workspace.
      final offered = ['HAR', 'ORB', noPodKey];
      expect([for (final k in offered) find.byKey(ValueKey('pick-$k')).evaluate().length], [1, 1, 1]);
      expect([
        for (final k in offered) tester.getTopLeft(find.byKey(ValueKey('pick-$k'))).dy,
      ], orderedEquals([for (final k in offered) tester.getTopLeft(find.byKey(ValueKey('pick-$k'))).dy]..sort()));
      expect(
        find.descendant(of: find.byKey(const ValueKey('pick-$noPodKey')), matching: find.text('Workspace')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('pick-$noPodKey')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('settings-pod')), matching: find.text('Workspace')),
        findsOneWidget,
      );
      // Issues only: projects, and the documents of a pod's Libraries, are a pod's.
      Finder field(String label) => find.descendant(of: workflow, matching: find.text(label));
      expect(field('Issue Statuses'), findsOneWidget);
      expect(field('Issue Labels'), findsOneWidget);
      expect(field('Project Statuses'), findsNothing);
      expect(field('Project Labels'), findsNothing);
      expect(field('Document Statuses'), findsNothing);
      expect(find.byKey(const ValueKey('add-project-status')), findsNothing);
      expect(find.byKey(const ValueKey('add-project-label')), findsNothing);
      expect(find.byKey(const ValueKey('add-document-status')), findsNothing);
      // The issue in no pod is counted on its status.
      expect(
        find.descendant(of: find.byKey(const ValueKey('status-Triage')), matching: find.text('1 issue')),
        findsOneWidget,
      );

      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('add-status')), matching: find.byType(EditableText)),
        'QA',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntil(tester, () => c.workspace!.noPod.statuses.contains('QA'));
      expect(c.workspace!.noPod.statuses, [
        'Triage',
        'Backlog',
        'Todo',
        'In Progress',
        'In Review',
        'QA',
        'Done',
        'Canceled',
      ]);
      expect(find.byKey(const ValueKey('status-QA')), findsOneWidget);
      expect(readme.readAsStringSync(), contains('  - QA\n'));

      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('add-label')), matching: find.byType(EditableText)),
        'errand',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await pumpUntil(tester, () => c.workspace!.noPod.labels.contains('errand'));
      expect(find.byKey(const ValueKey('label-errand')), findsOneWidget);
      expect(readme.readAsStringSync(), contains('labels:\n  - errand\n'));
      // The workspace's README alone: no pod's workflow changed.
      for (final MapEntry(key: k, value: before) in pods.entries) {
        expect(File('$ws/Pods/$k/README.md').readAsStringSync(), before, reason: k);
        expect(c.workspace!.pods[k]!.statuses, isNot(contains('QA')), reason: k);
        expect(c.workspace!.pods[k]!.labels, isNot(contains('errand')), reason: k);
      }

      // Renaming the label changes the issue in no pod that has it.
      unawaited(c.apply(const AddToList('$noPodKey-001', 'labels', 'errand')));
      await pumpUntil(tester, () => c.workspace!.issue('$noPodKey-001')!.labels.isNotEmpty);
      expect(c.workspace!.issue('$noPodKey-001')!.labels, ['errand']);
      await tester.tap(find.byKey(const ValueKey('rename-label-errand')));
      await tester.pumpAndSettle();
      await tester.enterText(pickerInput(), 'chore');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpUntil(tester, () => c.workspace!.noPod.labels.contains('chore'));
      expect(c.workspace!.issue('$noPodKey-001')!.labels, ['chore']);
      expect(readme.readAsStringSync(), contains('labels:\n  - chore\n'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a custom status shows as an accent ring, not as an error', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await tester.runAsync(
        () => c.apply(
          const SetPodList('HAR', 'statuses', [
            'Triage',
            'Backlog',
            'Todo',
            'In Progress',
            'QA',
            'In Review',
            'Done',
            'Canceled',
          ]),
        ),
      );
      await openSettings(tester);
      expect(
        find.descendant(of: find.byKey(const ValueKey('status-QA')), matching: find.text('unused')),
        findsOneWidget,
      );
    });
  });

  group('about', () {
    testWidgets('shows the version and build from pubspec.yaml, the format and the workspace', (tester) async {
      final (:c, :nav, :ws, :settings) = await boot(tester);
      await openSettings(tester);
      await tester.pump();
      final own = parsePubspecVersion(File('pubspec.yaml').readAsStringSync())!;
      final about = find.byKey(const ValueKey('section-About'));
      Finder row(String label) => find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
      final shown = '${own.version} (${own.build})';
      expect(find.descendant(of: about, matching: find.text(shown)), findsOneWidget);
      expect(find.descendant(of: row('Version'), matching: find.text(shown)), findsOneWidget);
      expect(find.text(c.root!), findsWidgets);
      expect(find.text('Install Command Line Tool'), findsOneWidget);
    });

    test('the version and build come from pubspec.yaml', () {
      expect(parsePubspecVersion('name: x\nversion: 1.2.3+42\n'), (version: '1.2.3', build: '42'));
      expect(parsePubspecVersion('version: "2.0.0"\n'), (version: '2.0.0', build: ''));
      expect(parsePubspecVersion('name: x\n'), isNull);
      // The bundled one is this package's own.
      final own = parsePubspecVersion(File('pubspec.yaml').readAsStringSync())!;
      expect(own.version, isNotEmpty);
    });
  });

  group('making a workspace', () {
    String plainFolder() {
      final dir = temp('tks_plain_');
      File('$dir/Ideas.md').writeAsStringSync('# Ideas\n');
      return dir;
    }

    testWidgets('a plain folder offers "Make it a workspace"; doing it writes README.md and asks for a pod', (
      tester,
    ) async {
      final dir = plainFolder();
      final (:c, :nav, :ws, :settings) = await boot(tester, workspace: dir);
      expect(c.workspace!.info.writable, isFalse);
      expect(find.byKey(const ValueKey('start')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('banner-init')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('init-workspace')), findsOneWidget);
      final title = find.descendant(of: find.byKey(const ValueKey('init-title')), matching: find.byType(EditableText));
      expect((tester.widget(title) as EditableText).controller.text, dir.split('/').last); // the folder's name
      await tester.enterText(title, 'Side projects');
      await tester.tap(find.text('Make workspace'));
      await pumpUntil(tester, () => find.byKey(const ValueKey('new-pod')).evaluate().isNotEmpty);
      expect(c.workspace!.info.writable, isTrue);
      expect(
        File('$dir/README.md').readAsStringSync(),
        startsWith('---\ntype: workspace\ntitle: "Side projects"\nformat: 2\n'),
      );
      expect(File('$dir/Ideas.md').readAsStringSync(), '# Ideas\n'); // untouched
      expect(find.byKey(const ValueKey('banner-init')), findsNothing);
      expect(find.byKey(const ValueKey('start')), findsNothing, reason: 'a workspace: the shell');
      // The next step, making a pod, is open (checked above).
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a folder from a newer TickifyAI is read-only with no offer to convert it', (tester) async {
      final dir = temp('tks_newer_');
      File('$dir/README.md').writeAsStringSync('---\ntype: workspace\nformat: 99\n---\n');
      await boot(tester, workspace: dir);
      expect(find.byKey(const ValueKey('banner-init')), findsNothing);
      expect(find.byKey(const ValueKey('home-init')), findsNothing);
      expect(find.byKey(const ValueKey('home-read-only')), findsOneWidget);
    });
  });

  testWidgets('golden: Settings', (tester) async {
    await boot(
      tester,
      workspace: copyFixture(fixedName: 'tks_golden_settings'),
      settings: AppSettings()..mode = AppearanceMode.dark,
    );
    await openSettings(tester);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/settings_dark.png'));
  });
}

extension<T> on T {
  void let(void Function(T) f) => f(this);
}
