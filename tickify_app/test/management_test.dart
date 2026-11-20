import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// Navigation and management: back/forward, the pod "+" menu, the new-issue dialog's pod and project, project and
/// milestone status, dates and names, the Milestones tab; against real files.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  WorkspaceRepository? lastController;

  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture();
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps
      ..add(ws)
      ..add(support);
    final c = WorkspaceRepository(supportDir: support);
    lastController = c;
    await tester.runAsync(() async {
      await c.open(ws);
      // Lint runs in the background and adds the Problems count to the sidebar: wait, so goldens are stable.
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

  /// Waits (in real time, since writes are real) until [done], then the frames it causes.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50)); // the test clock too: a write may wait on a timer
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened; last notice: ${lastController?.notice.value?.text}');
  }

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k, {bool meta = false, bool shift = false}) async {
    if (meta) await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(k);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (meta) await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  group('sidebar', () {
    testWidgets(
      'has no search (it is at the top) and no global "+"; a pod\'s "+" offers issue, project and document, never a pod',
      (tester) async {
        await boot(tester);
        expect(find.byKey(const ValueKey('search-bar')), findsOneWidget); // at the top of the canvas now
        expect(find.byKey(const ValueKey('sidebar-new')), findsNothing);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('sidebar-6')))); // Harbor's header
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('pod-new-HAR')));
        await tester.pumpAndSettle();
        for (final k in ['issue', 'project', 'document']) {
          expect(find.byKey(ValueKey('new-$k')), findsOneWidget, reason: k);
        }
        expect(find.byKey(const ValueKey('new-pod')), findsNothing);
      },
    );

    testWidgets('New issue from a pod\'s "+" starts in that pod, in its Triage', (tester) async {
      await boot(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('sidebar-6'))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pod-new-HAR')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-issue')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('create-pod')), matching: find.text('Harbor')),
        findsOneWidget,
      );
      expect(find.text('No project (Triage)'), findsOneWidget);
    });

    testWidgets('Cmd+N opens the palette on "New": issue, project, document, pod', (tester) async {
      await boot(tester);
      await key(tester, LogicalKeyboardKey.keyN, meta: true);
      final palette = find.byKey(const ValueKey('palette-commands'));
      for (final item in ['New issue', 'New project…', 'New document…', 'New pod…']) {
        expect(
          find.descendant(of: palette, matching: find.text(item)),
          findsOneWidget,
          reason: item,
        );
      }
      expect(find.descendant(of: palette, matching: find.text('Go back')), findsNothing); // only what starts with New
      expect(find.descendant(of: palette, matching: find.text('New milestone…')), findsNothing); // no project in view
    });

    testWidgets('the pod dialog has no Members field', (tester) async {
      await boot(tester);
      await tester.tap(find.byKey(const ValueKey('sidebar-new-pod')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pod-members')), findsNothing);
      expect(find.text('Members'), findsNothing);
    });
  });

  group('back and forward', () {
    testWidgets('the sidebar arrows and Cmd+[ / Cmd+] go back and forward', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      nav.go(const IssueTarget('ORB-003'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-back')));
      await tester.pumpAndSettle();
      expect(nav.current, const ProjectTarget('P-ORB-001'));

      await tester.tap(find.byKey(const ValueKey('nav-forward')));
      await tester.pumpAndSettle();
      expect(nav.current, const IssueTarget('ORB-003'));

      await tester.tap(find.byKey(const ValueKey('nav-back')));
      await tester.pumpAndSettle();
      expect(nav.current, const ProjectTarget('P-ORB-001'));
      await key(tester, LogicalKeyboardKey.bracketRight, meta: true);
      expect(nav.current, const IssueTarget('ORB-003'));
      await key(tester, LogicalKeyboardKey.bracketLeft, meta: true);
      expect(nav.current, const ProjectTarget('P-ORB-001'));

      // Going somewhere new forgets what was ahead.
      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      expect(nav.canGoForward, isFalse);
    });

    testWidgets('details pages have no Back link of their own: the shell\'s arrows do that', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final target in const [
        IssueTarget('ORB-003'),
        MilestoneTarget('P-ORB-001', 'M1'),
        DocTarget('Pods/ORB/Library/Vision.md'),
        ProjectTarget('P-ORB-001'),
      ]) {
        nav.go(target);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('back')), findsNothing, reason: '$target');
        expect(find.text('Back'), findsNothing, reason: '$target');
      }
      expect(find.byKey(const ValueKey('nav-back')), findsOneWidget);
    });
  });

  group('new issue: pod and project', () {
    Future<void> openCreate(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('create')), findsOneWidget);
    }

    Future<void> pick(WidgetTester tester, String chip) async {
      await tester.tap(find.byKey(ValueKey('create-$chip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('picker')), findsOneWidget);
    }

    testWidgets('the project choice is the chosen pod\'s; another pod clears the project; Any pod shows all', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      await openCreate(tester);
      expect(
        find.descendant(of: find.byKey(const ValueKey('create-project')), matching: find.text('P-ORB-001 Engine')),
        findsOneWidget,
      );

      await pick(tester, 'project'); // Orbit's pod: only Orbit's projects
      final picker = find.byKey(const ValueKey('picker'));
      expect(find.descendant(of: picker, matching: find.text('P-ORB-002 Docs')), findsOneWidget);
      expect(find.descendant(of: picker, matching: find.text('P-HAR-001 Portal')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await pick(tester, 'pod');
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.text('Harbor')));
      await tester.pumpAndSettle();
      // Another pod: the project is cleared, and the choice is now Harbor's.
      expect(
        find.descendant(of: find.byKey(const ValueKey('create-project')), matching: find.text('No project (Triage)')),
        findsOneWidget,
      );
      await pick(tester, 'project');
      expect(find.descendant(of: picker, matching: find.text('P-HAR-001 Portal')), findsOneWidget);
      expect(find.descendant(of: picker, matching: find.text('P-ORB-001 Engine')), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await pick(tester, 'pod');
      await tester.tap(find.text('Any pod'));
      await tester.pumpAndSettle();
      await pick(tester, 'project'); // every project, with its pod
      for (final p in ['P-HAR-001 Portal', 'P-ORB-001 Engine', 'P-ORB-002 Docs']) {
        expect(
          find.descendant(of: picker, matching: find.text(p)),
          findsOneWidget,
          reason: p,
        );
      }
      await tester.tap(find.descendant(of: picker, matching: find.text('P-ORB-002 Docs'))); // a project sets its pod
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('create-pod')), matching: find.text('Orbit')),
        findsOneWidget,
      );
    });

    testWidgets('no pod and no project: it says so instead of guessing', (tester) async {
      await boot(tester);
      await openCreate(tester);
      await pick(tester, 'pod');
      await tester.tap(find.text('Any pod'));
      await tester.pumpAndSettle();
      await tester.enterText(field('create-title'), 'Orphan');
      await tester.tap(find.text('Create issue'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Choose a pod'), findsOneWidget);
      expect(find.byKey(const ValueKey('create')), findsOneWidget);
    });
  });

  group('resources', () {
    testWidgets('a pod\'s Library is only its Library: no project documents, nothing of the workspace\'s', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-Pods/ORB/Library/Vision.md')), findsOneWidget);
      expect(find.byKey(const ValueKey('library-Pods/ORB/Projects/P-ORB-001/Library/Design.md')), findsNothing);
      final tree = find.byKey(const ValueKey('library-tree'));
      expect(find.descendant(of: tree, matching: find.text('P-ORB-001 Engine')), findsNothing);
    });

    testWidgets(
      'a project\'s Library tab: its own documents; New folder and New document in the tab bar make them there',
      (tester) async {
        final (:c, :nav, :ws) = await boot(tester);
        nav.openProject('P-ORB-001', tab: ProjectTab.library);
        await tester.pumpAndSettle();
        const lib = 'Pods/ORB/Projects/P-ORB-001/Library';
        expect(find.byKey(const ValueKey('library-$lib/Design.md')), findsOneWidget);
        expect(find.byKey(const ValueKey('library-Pods/ORB/Library/Vision.md')), findsNothing); // the pod's
        final tabs = tester.getRect(find.byKey(const ValueKey('tab-Library')));
        for (final b in ['library-new-folder', 'library-new-document']) {
          final button = tester.getRect(find.byKey(ValueKey(b)));
          expect((button.center.dy - tabs.center.dy).abs(), lessThan(2), reason: '$b, level with the tabs');
        }
        await tester.tap(find.byKey(const ValueKey('library-new-folder')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(of: find.byKey(const ValueKey('library-tree')), matching: find.byType(EditableText)),
          'Specs',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        for (var k = 0; k < 100 && !Directory('$ws/$lib/Specs').existsSync(); k++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        }
        await tester.pumpAndSettle();
        expect(Directory('$ws/$lib/Specs').existsSync(), isTrue);
      },
    );
  });

  group('projects', () {
    testWidgets('a project\'s status is changed from its page', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-status')));
      await tester.pumpAndSettle();
      for (final s in defaultProjectStatuses) {
        expect(find.text(s), findsWidgets, reason: s);
      }
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.text('Live')));
      await until(tester, () => c.workspace!.project('P-ORB-001')!.status == 'Live');
      expect(File('$ws/Pods/ORB/Projects/P-ORB-001/README.md').readAsStringSync(), contains('status: Live'));
      expect(
        find.descendant(of: find.byKey(const ValueKey('project-status')), matching: find.text('Live')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the Projects list has a Status column: its button picks another, and does not open the project', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('project-status-P-ORB-002'));
      expect(
        find.descendant(of: find.byKey(const ValueKey('project-columns')), matching: find.text('Status')),
        findsOneWidget,
      );
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(nav.current, const PodProjectsTarget('ORB')); // still the list
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.text('Live')));
      await until(tester, () => c.workspace!.project('P-ORB-002')!.status == 'Live');
      expect(File('$ws/Pods/ORB/Projects/P-ORB-002/README.md').readAsStringSync(), contains('status: Live'));
      // A click elsewhere on the row still opens it.
      await tester.tap(find.text('Docs'));
      await tester.pumpAndSettle();
      expect(nav.current, isA<ProjectTarget>());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a project is renamed from its title: only its README changes, and nothing moves', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      final before = Directory('$ws/Pods/ORB/Projects/P-ORB-001').listSync(recursive: true).map((e) => e.path).toSet();
      await tester.tap(find.byKey(const ValueKey('project-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        'Engine two',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(tester, () => c.workspace!.project('P-ORB-001')!.title == 'Engine two');
      expect(
        find.descendant(of: find.byKey(const ValueKey('project-rename')), matching: find.text('Engine two')),
        findsOneWidget,
      );
      final readme = File('$ws/Pods/ORB/Projects/P-ORB-001/README.md').readAsStringSync();
      expect(readme, contains('title: "Engine two"'));
      expect(readme, contains('\n# P-ORB-001 Engine two\n'));
      expect(Directory('$ws/Pods/ORB/Projects/P-ORB-001').listSync(recursive: true).map((e) => e.path).toSet(), before);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the target date is typed in, checked, and can be cleared', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('project-target')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        'next week',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Use YYYY-MM-DD, like 2027-03-31'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        '2027-03-31',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(tester, () => c.workspace!.project('P-ORB-001')!.targetDate == '2027-03-31');
      expect(find.text('Target 2027-03-31'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('projects have no lead: not in the list, the page, the dialog or the file', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      expect(find.text('Lead'), findsNothing);
      await tester.tap(find.text('New project'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('project-lead')), findsNothing);
      await tester.enterText(field('project-title'), 'Telemetry');
      await tester.tap(find.text('Create project'));
      await until(tester, () => c.workspace!.projects.containsKey('P-ORB-003'));
      expect(File('$ws/Pods/ORB/Projects/P-ORB-003/README.md').readAsStringSync(), isNot(contains('lead')));
      expect(find.textContaining('Lead'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('milestones', () {
    testWidgets('the Milestones tab lists them with status, progress and date; the status follows from the issues', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      c.clock = Clock.fixed(DateTime.utc(2026, 11, 15, 12));
      nav.openProject('P-ORB-001', tab: ProjectTab.milestones);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tab-Milestones')), findsOneWidget);
      expect(find.byKey(const ValueKey('milestone-M0')), findsOneWidget);
      expect(find.byKey(const ValueKey('milestone-M1')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('milestone-M1')), matching: find.text('2026-12-01')),
        findsOneWidget,
      ); // M1's target date
      String status(String id) => tester
          .widget<Text>(find.descendant(of: find.byKey(ValueKey('milestone-status-$id')), matching: find.byType(Text)))
          .data!;
      Color? dateColor(String id) => tester
          .widget<Text>(find.descendant(of: find.byKey(ValueKey('milestone-date-$id')), matching: find.byType(Text)))
          .style
          ?.color;
      final project = c.workspace!.project('P-ORB-001')!;
      expect(status('M0'), 'In Progress');
      expect(status('M1'), 'Planned'); // nothing in it has been started
      expect(status('M0'), milestoneStatus(c.workspace!, project, 'M0'));
      final progress = milestoneProgress(c.workspace!, project, 'M0');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('milestone-M0')),
          matching: find.text('${progress.done}/${progress.total}'),
        ),
        findsOneWidget,
      );

      // A status is not set here: a click on it opens the milestone, as anywhere on the row; no picker.
      final onTime = dateColor('M1');
      unawaited(c.apply(const SetProperty('ORB-011', 'status', 'In Progress')));
      await until(tester, () => c.workspace!.issue('ORB-011')!.status == 'In Progress');
      expect(status('M1'), 'In Progress');

      // Past its target date and not closed: the date is in the warning color.
      c.clock = Clock.fixed(DateTime.utc(2026, 12, 20, 12));
      unawaited(c.apply(const SetProperty('ORB-011', 'status', 'Todo')));
      await until(tester, () => c.workspace!.issue('ORB-011')!.status == 'Todo');
      expect(dateColor('M1'), isNot(onTime));
      expect(dateColor('M1'), dateColor('M0'));

      await tester.tap(find.byKey(const ValueKey('milestone-status-M1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('picker')), findsNothing);
      expect(nav.current, const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('New milestone makes M2 and opens it', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.openProject('P-ORB-001', tab: ProjectTab.milestones);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New milestone'));
      await tester.pumpAndSettle();
      await tester.enterText(field('milestone-name'), 'Telemetry');
      await tester.enterText(field('milestone-date'), 'soon');
      await tester.pumpAndSettle();
      expect(find.text('Use YYYY-MM-DD, like 2027-03-31'), findsOneWidget);
      await tester.enterText(field('milestone-date'), '2027-02-01');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create milestone'));
      await until(tester, () => c.workspace!.project('P-ORB-001')!.milestones.containsKey('M2'));
      expect(File('$ws/Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M2.md').existsSync(), isTrue);
      expect(nav.current, const MilestoneTarget('P-ORB-001', 'M2'));
      expect(find.text('Target 2027-02-01'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a project with no milestones says what they are and offers the first', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.openProject('P-HAR-001', tab: ProjectTab.milestones);
      await tester.pumpAndSettle();
      // Harbor's project has milestones; make an empty one.
      final r = await tester.runAsync(() => c.apply(const CreateProject('ORB', 'Fresh')));
      expect(r, isA<Applied>());
      nav.openProject('P-ORB-003', tab: ProjectTab.milestones);
      await tester.pumpAndSettle();
      expect(find.text('No milestones yet'), findsOneWidget);
      expect(find.text('New milestone'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('the milestone page changes target date and name; its status is shown, not set', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('milestone-status')), matching: find.text('Planned')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('milestone-status')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('picker')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('milestone-target')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        '2027-05-01',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(
        tester,
        () => c.workspace!.project('P-ORB-001')!.milestones['M1']!.note.string('target_date') == '2027-05-01',
      );

      await tester.tap(find.byKey(const ValueKey('milestone-rename')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        'Serializers',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(tester, () => c.workspace!.project('P-ORB-001')!.milestones['M1']!.title == 'M1 Serializers');
      // A rename edits the one file: nothing moves (format/v2.md F-27).
      expect(
        File('$ws/Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M1.md').readAsStringSync(),
        contains('title: "Serializers"'),
      );
      expect(Directory('$ws/Pods/ORB/Projects/P-ORB-001/Milestones').listSync(), hasLength(2));
      expect(find.text('M1 Serializers'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('New milestone from the palette needs a project in view', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.keyK, meta: true);
      expect(find.text('New milestone…'), findsOneWidget);
    });
  });

  group('sidebar rows and the search pill', () {
    testWidgets('only Triage, Projects and Documents per pod; inside a project its pod\'s Projects is marked', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final gone in ['P-ORB-001 Engine', 'M1 Writers', 'P-HAR-001 Portal']) {
        final inSidebar = find.ancestor(of: find.text(gone), matching: find.byKey(const ValueKey('sidebar-list')));
        expect(inSidebar, findsNothing, reason: gone);
      }
      // Orbit's rows are 12 (Triage), 13 (Issues), 14 (Projects), 15 (Library), after All Pods' two. A project page marks Projects.
      Color? fill(int k) =>
          ((tester.widget(
                    find
                        .descendant(of: find.byKey(ValueKey('sidebar-$k')), matching: find.byType(AnimatedContainer))
                        .first,
                  ) as AnimatedContainer).decoration
                  as BoxDecoration?)
              ?.color;
      final unmarked = fill(14);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      expect(fill(14), isNot(unmarked));
      nav.go(const IssueTarget('ORB-018')); // a Triage issue marks Triage
      await tester.pumpAndSettle();
      expect(fill(12), isNot(unmarked));
      expect(fill(14), unmarked);
    });

    testWidgets('the search bar\'s keycap sits inside it, not the full height', (tester) async {
      await boot(tester);
      final pill = tester.getRect(find.byKey(const ValueKey('search-bar')));
      final kbd = tester.getRect(
        find.descendant(of: find.byKey(const ValueKey('search-bar')), matching: find.text('⌘K')),
      );
      expect(pill.height, 36);
      expect(kbd.height, lessThan(pill.height - 10));
      expect(kbd.center.dy, closeTo(pill.center.dy, 1));
    });
  });

  group('triage', () {
    testWidgets('typing in Triage\'s top row and pressing Enter makes a Triage issue, and is ready for the next', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TriageTarget('HAR'));
      await tester.pumpAndSettle();
      expect(find.text('New issue in Harbor Triage'), findsOneWidget);
      final input = field('triage-quick-add');
      await tester.tap(find.byKey(const ValueKey('triage-quick-add')));
      await tester.pump();
      await tester.enterText(input, 'Billing is down');
      await tester.pump();
      expect(find.text('to add'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Billing is down'));
      final first = c.workspace!.issues.values.firstWhere((i) => i.title == 'Billing is down');
      expect((first.podKey, first.projectId, first.inTriage), ('HAR', null, true));
      expect(File('$ws/Pods/HAR/Issues/${first.id}.md').existsSync(), isTrue);
      expect(nav.selection.current, first.id);
      expect((tester.widget(input) as EditableText).controller.text, '');
      expect((tester.widget(input) as EditableText).focusNode.hasFocus, isTrue); // ready for the next

      await tester.enterText(input, 'And the queue');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'And the queue'));
      expect(c.workspace!.issues.values.where((i) => i.podKey == 'HAR' && i.inTriage), hasLength(2));
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an empty title makes nothing; Esc hands the keyboard back', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TriageTarget('HAR'));
      await tester.pumpAndSettle();
      final before = c.workspace!.issues.length;
      await tester.tap(find.byKey(const ValueKey('triage-quick-add')));
      await tester.enterText(field('triage-quick-add'), '   ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.workspace!.issues.length, before);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect((tester.widget(field('triage-quick-add')) as EditableText).focusNode.hasFocus, isFalse);
    });

    testWidgets('C on Triage opens the dialog without pod, project or milestone: they are implied', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      await key(tester, LogicalKeyboardKey.keyC);
      expect(find.text('New issue · Orbit Triage'), findsOneWidget);
      for (final chip in ['pod', 'project', 'milestone']) {
        expect(find.byKey(ValueKey('create-$chip')), findsNothing, reason: chip);
      }
      expect(find.byKey(const ValueKey('create-priority')), findsOneWidget);
    });

    testWidgets('a read-only workspace has no quick add', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      File('$ws/README.md').writeAsStringSync('# Not a workspace any more\n');
      await tester.runAsync(c.reload);
      await tester.pumpAndSettle();
      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      expect(c.workspace!.info.writable, isFalse);
      expect(find.byKey(const ValueKey('triage-quick-add')), findsNothing);
      await tester.runAsync(() => c.search!.close()); // the reload's index sync, before teardown removes its folder
    });
  });

  testWidgets(
    'goldens: the Milestones tab, a status picker, the new-issue dialog\'s pod and project, Triage\'s quick add',
    (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));

      c.clock = Clock.fixed(DateTime.utc(2026, 11, 15, 12)); // before the milestones' target dates: none is late
      nav.openProject('P-ORB-001', tab: ProjectTab.milestones);
      await tester.pumpAndSettle();
      await golden('project_milestones_dark');

      await tester.tap(find.byKey(const ValueKey('project-status')));
      await tester.pumpAndSettle();
      await golden('project_status_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pumpAndSettle();
      await golden('create_pod_project_dark');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('triage-quick-add')));
      await tester.enterText(field('triage-quick-add'), 'Crash when the vault is empty');
      await tester.pumpAndSettle();
      await golden('triage_quick_add_dark');
    },
  );
}
