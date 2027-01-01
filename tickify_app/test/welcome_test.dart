import 'dart:async';
import 'dart:io';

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

/// A new workspace's welcome, the empty scenes of the Triage filter and Needs attention, and the way in from the
/// Start view.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  /// A workspace with nothing in it; at a fixed path for goldens, which draw it. (Only one test may use the fixed
  /// path: an edit lock left by an earlier test's fake clock would hold it.)
  String emptyWorkspace({bool fixed = false}) {
    final dir = fixed
        ? Directory('${Directory.systemTemp.path}/tks_welcome_ws')
        : Directory.systemTemp.createTempSync('tks_welcome_');
    if (fixed && dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync();
    File('${dir.path}/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Side Projects"\nformat: 2\n---\n');
    File('${dir.path}/$agentGuidePath').writeAsStringSync(withAgentGuide(null)); // as a workspace made here has
    temps.add(dir.path);
    return dir.resolveSymbolicLinksSync();
  }

  Future<({WorkspaceRepository c, Nav nav})> boot(WidgetTester tester, {String? open}) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.add(support);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    if (open != null) await tester.runAsync(() => c.open(open));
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
    return (c: c, nav: nav);
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened');
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  bool enabled(WidgetTester tester, String k) =>
      tester.widget<GestureDetector>(find.descendant(of: key(k), matching: find.byType(GestureDetector)).first).onTap !=
      null;

  testWidgets('a new workspace welcomes: pod, then project, then the first issue; then the usual Home', (tester) async {
    final (:c, :nav) = await boot(tester, open: emptyWorkspace());
    expect(key('welcome'), findsOneWidget);
    expect(find.text('Welcome to Side Projects'), findsOneWidget);
    expect(key('welcome-pod'), findsOneWidget);
    expect(enabled(tester, 'welcome-project'), isFalse, reason: 'a project needs a pod');
    expect(enabled(tester, 'welcome-issue'), isFalse);
    await tester.tap(key('welcome-pod'));
    await tester.pumpAndSettle();
    expect(key('new-pod'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    unawaited(c.apply(const CreatePod('SID', 'Side')));
    await until(tester, () => c.workspace!.pods.isNotEmpty);
    expect(key('welcome-pod'), findsNothing, reason: 'done');
    expect(find.descendant(of: key('welcome-step-1'), matching: find.text('Done')), findsOneWidget);
    expect(enabled(tester, 'welcome-project'), isTrue);
    await tester.tap(key('welcome-project'));
    await tester.pumpAndSettle();
    expect(key('new-project'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    unawaited(c.apply(const CreateProject('SID', 'Launch')));
    await until(tester, () => c.workspace!.projects.isNotEmpty);
    expect(find.descendant(of: key('welcome-step-2'), matching: find.text('Done')), findsOneWidget);
    unawaited(c.apply(const CreateIssue('SID', 'Write the landing page')));
    await until(tester, () => c.workspace!.issues.isNotEmpty);
    expect(key('welcome'), findsNothing);
    expect(find.text('Make something'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an empty Triage and an empty Needs attention are scenes, not a bare line', (tester) async {
    final (:c, :nav) = await boot(tester, open: emptyWorkspace());
    unawaited(c.apply(const CreatePod('SID', 'Side')));
    await until(tester, () => c.workspace!.pods.isNotEmpty);
    nav.go(const PodIssuesTarget('SID'));
    await tester.pumpAndSettle();
    // No issue at all yet: the issues scene (Triage is a filter of the list, and there is nothing to filter).
    expect(key('issues-empty'), findsOneWidget);
    expect(key('quick-add-SID'), findsOneWidget, reason: 'the quick add stays above it');
    // With an issue, and none in Triage, the Triage filter has nothing to show: its own scene.
    unawaited(c.apply(const CreateIssue('SID', 'Write the landing page')));
    await until(tester, () => c.workspace!.issues.isNotEmpty);
    final id = c.workspace!.issues.keys.single;
    expect(c.workspace!.issue(id)!.inTriage, isTrue, reason: 'a pod\'s own issue starts there');
    unawaited(c.apply(SetProperty(id, 'status', 'Todo')));
    await until(tester, () => !c.workspace!.issue(id)!.inTriage);
    expect(key('row-$id'), findsOneWidget);
    expect(key('triage-empty'), findsNothing);
    await tester.tap(key('filter-Triage'));
    await tester.pumpAndSettle();
    expect(key('triage-empty'), findsOneWidget);
    expect(find.text('Triage is clear'), findsOneWidget);
    expect(key('row-$id'), findsNothing);
    expect(key('quick-add-SID'), findsOneWidget, reason: 'the quick add stays above it');
    nav.go(const NeedsAttentionTarget());
    await tester.pumpAndSettle();
    expect(key('attention-empty'), findsOneWidget);
    expect(find.text('Nothing waiting on you'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('opening a workspace from the Start view cross-fades into it', (tester) async {
    final ws = copyFixture();
    temps.add(ws);
    final (:c, :nav) = await boot(tester);
    expect(key('start-layer'), findsOneWidget);
    await tester.runAsync(() => c.open(ws));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(key('start-layer'), findsOneWidget, reason: 'mid-way, both');
    expect(key('shell-layer'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(key('start-layer'), findsNothing);
    expect(key('shell-layer'), findsOneWidget);
  });

  testWidgets('every empty list is a scene, bare (no filters): issues, projects, a Library, milestones, documents', (
    tester,
  ) async {
    final (:c, :nav) = await boot(tester, open: emptyWorkspace());
    unawaited(c.apply(const CreatePod('SID', 'Side')));
    await until(tester, () => c.workspace!.pods.isNotEmpty);
    nav.go(const PodIssuesTarget('SID'));
    await tester.pumpAndSettle();
    expect(key('issues-empty'), findsOneWidget);
    expect(find.text('No issues here'), findsOneWidget);
    expect(key('filter-Ready'), findsNothing); // nothing to filter yet
    nav.go(const PodProjectsTarget('SID'));
    await tester.pumpAndSettle();
    expect(key('projects-empty'), findsOneWidget);
    nav.go(const LibraryTarget('SID'));
    await tester.pumpAndSettle();
    expect(key('library-empty'), findsOneWidget);
    unawaited(c.apply(const CreateProject('SID', 'Launch')));
    await until(tester, () => c.workspace!.projects.isNotEmpty);
    final p = c.workspace!.projects.keys.single;
    nav.openProject(p, tab: ProjectTab.milestones);
    await tester.pumpAndSettle();
    expect(key('milestones-empty'), findsOneWidget);
    // A project without issues or documents: no filters or headings, only what an empty tab says.
    for (final (tab, empty) in [(ProjectTab.issues, 'issues-empty'), (ProjectTab.library, 'library-empty')]) {
      nav.setTab(p, tab);
      await tester.pumpAndSettle();
      expect(key(empty), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-Ready')), findsNothing);
      expect(find.byKey(const ValueKey('group-by')), findsNothing);
    }
    // With an issue the filters can hide, they are there, and say when they hide everything.
    unawaited(c.apply(CreateIssue('SID', 'First', project: p)));
    await until(tester, () => c.workspace!.issues.isNotEmpty);
    nav.setTab(p, ProjectTab.issues);
    await tester.pumpAndSettle();
    await tester.tap(key('filter-Blocked'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an issue\'s breadcrumb is its path on disk, by IDs; the steps that are views go there', (tester) async {
    final ws = copyFixture();
    temps.add(ws);
    final (:c, :nav) = await boot(tester, open: ws);
    Finder crumb(String label) => find.descendant(of: key('path-crumbs'), matching: key('crumb-$label'));

    nav.go(const IssueTarget('ORB-018')); // in no project
    await tester.pumpAndSettle();
    for (final step in ['Pods', 'ORB', 'Issues', 'ORB-018']) {
      expect(crumb(step), findsOneWidget, reason: step);
    }
    expect(find.descendant(of: key('path-crumbs'), matching: find.textContaining('Orbit')), findsNothing);
    // It is in Triage, which is a status and no place: its folder's step leads to the pod's Issues, which lists
    // it; and so does the pod's step.
    await tester.tap(crumb('Issues'));
    await tester.pumpAndSettle();
    expect(nav.current, const PodIssuesTarget('ORB'));
    expect(crumb('Triage'), findsNothing);
    expect(crumb('Issues'), findsOneWidget);
    expect(key('row-ORB-018'), findsOneWidget);
    nav.go(const IssueTarget('ORB-018'));
    await tester.pumpAndSettle();
    await tester.tap(crumb('ORB'));
    await tester.pumpAndSettle();
    expect(nav.current, const PodIssuesTarget('ORB'));
    expect(crumb('Issues'), findsOneWidget);
    nav.go(const IssueTarget('ORB-019')); // in no project, past Triage
    await tester.pumpAndSettle();
    await tester.tap(crumb('Issues'));
    await tester.pumpAndSettle();
    expect(nav.current, const PodIssuesTarget('ORB'));

    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    expect(crumb('ORB-007'), findsOneWidget);
    await tester.tap(crumb('Projects'));
    await tester.pumpAndSettle();
    expect(nav.current, const PodProjectsTarget('ORB'));
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    await tester.tap(crumb('P-ORB-001'));
    await tester.pumpAndSettle();
    expect(nav.current, const ProjectTarget('P-ORB-001'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the work prompt is "Build with AI"', (tester) async {
    final ws = copyFixture();
    temps.add(ws);
    final (:c, :nav) = await boot(tester, open: ws);
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: key('ai-prompt'), matching: find.text('Build with AI')), findsOneWidget);
    await tester.tap(key('ai-prompt'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Build with AI · ORB-007'), findsOneWidget);
  });

  testWidgets('goldens: the welcome (first step, then the second), empty Triage, empty Needs attention', (
    tester,
  ) async {
    final (:c, :nav) = await boot(tester, open: emptyWorkspace(fixed: true));
    Future<void> golden(String name) => expectLater(find.byType(Shell), matchesGoldenFile('goldens/$name.png'));
    await golden('welcome_dark');
    unawaited(c.apply(const CreatePod('SID', 'Side')));
    await until(tester, () => c.workspace!.pods.isNotEmpty);
    await tester.pump(const Duration(seconds: 5));
    await golden('welcome_step2_dark');
    nav.go(const PodIssuesTarget('SID'));
    await tester.pumpAndSettle();
    await golden('issues_empty_dark');
    nav.go(const NeedsAttentionTarget());
    await tester.pumpAndSettle();
    await golden('attention_empty_dark');
    nav.go(const LibraryTarget('SID'));
    await tester.pumpAndSettle();
    await golden('pod_library_empty_dark');
    // Triage, empty: the pod's Issues with the Triage filter on, once its only issue is sorted. (Last: with an
    // issue the welcome is over.)
    unawaited(c.apply(const CreateIssue('SID', 'Write the landing page')));
    await until(tester, () => c.workspace!.issues.isNotEmpty);
    final id = c.workspace!.issues.keys.single;
    unawaited(c.apply(SetProperty(id, 'status', 'Todo')));
    await until(tester, () => !c.workspace!.issue(id)!.inTriage);
    nav.go(const PodIssuesTarget('SID'));
    await tester.pumpAndSettle();
    await tester.tap(key('filter-Triage'));
    await tester.pumpAndSettle();
    expect(key('triage-empty'), findsOneWidget);
    await golden('triage_empty_dark');
    await tester.pump(const Duration(seconds: 5));
  });
}
