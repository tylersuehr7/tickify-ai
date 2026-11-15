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

/// A new workspace's welcome, the empty scenes of Triage and Needs attention, and the way in from the Start view.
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
    File('${dir.path}/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Side Projects"\nformat: 1\n---\n');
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

  testWidgets('a new workspace welcomes: team, then project, then the first issue; then the usual Home', (
    tester,
  ) async {
    final (:c, :nav) = await boot(tester, open: emptyWorkspace());
    expect(key('welcome'), findsOneWidget);
    expect(find.text('Welcome to Side Projects'), findsOneWidget);
    expect(key('welcome-team'), findsOneWidget);
    expect(enabled(tester, 'welcome-project'), isFalse, reason: 'a project needs a team');
    expect(enabled(tester, 'welcome-issue'), isFalse);
    await tester.tap(key('welcome-team'));
    await tester.pumpAndSettle();
    expect(key('new-team'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    unawaited(c.apply(const CreateTeam('SID', 'Side')));
    await until(tester, () => c.workspace!.teams.isNotEmpty);
    expect(key('welcome-team'), findsNothing, reason: 'done');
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
    unawaited(c.apply(const CreateTeam('SID', 'Side')));
    await until(tester, () => c.workspace!.teams.isNotEmpty);
    nav.go(const TriageTarget('SID'));
    await tester.pumpAndSettle();
    expect(key('triage-empty'), findsOneWidget);
    expect(find.text('Triage is clear'), findsOneWidget);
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
    unawaited(c.apply(const CreateTeam('SID', 'Side')));
    await until(tester, () => c.workspace!.teams.isNotEmpty);
    nav.go(const TeamIssuesTarget('SID'));
    await tester.pumpAndSettle();
    expect(key('issues-empty'), findsOneWidget);
    expect(find.text('No issues here'), findsOneWidget);
    expect(key('filter-Ready'), findsNothing); // nothing to filter yet
    nav.go(const TeamProjectsTarget('SID'));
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
    for (final (tab, empty) in [(ProjectTab.issues, 'issues-empty'), (ProjectTab.documents, 'documents-empty')]) {
      nav.setTab(p, tab);
      await tester.pumpAndSettle();
      expect(key(empty), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-Ready')), findsNothing);
      expect(find.byKey(const ValueKey('group-by')), findsNothing);
      expect(find.byKey(const ValueKey('documents-filter')), findsNothing);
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

  testWidgets('an issue\'s breadcrumb is where it lives in the app: a Triage issue moved to Backlog is in Issues', (
    tester,
  ) async {
    final ws = copyFixture();
    temps.add(ws);
    final (:c, :nav) = await boot(tester, open: ws);
    unawaited(c.apply(const SetTeamList('ORB', 'statuses', defaultTeamStatuses)));
    await until(tester, () => c.workspace!.teams['ORB']!.statuses.contains('Triage'));
    unawaited(c.apply(const SetProperty('ORB-018', 'status', 'Triage')));
    await until(tester, () => c.workspace!.issue('ORB-018')!.status == 'Triage');
    Finder crumb(String label) => find.descendant(of: key('path-crumbs'), matching: key('crumb-$label'));

    nav.go(const IssueTarget('ORB-018'));
    await tester.pumpAndSettle();
    expect(crumb('Orbit'), findsOneWidget);
    expect(crumb('Triage'), findsOneWidget);
    unawaited(c.apply(const SetProperty('ORB-018', 'status', 'Backlog')));
    await until(tester, () => c.workspace!.issue('ORB-018')!.status == 'Backlog');
    expect(crumb('Triage'), findsNothing, reason: 'the file is still in Triage/, but the issue is in Issues');
    expect(crumb('Issues'), findsOneWidget);
    await tester.tap(crumb('Issues'));
    await tester.pumpAndSettle();
    expect(nav.current, const TeamIssuesTarget('ORB'));

    await tester.pump(const Duration(seconds: 5)); // the toast, which sits over the bar, goes
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    final p = c.workspace!.project('P-ORB-001')!;
    expect(crumb('Projects'), findsOneWidget);
    await tester.tap(crumb('${p.id} ${p.title}'));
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
    unawaited(c.apply(const CreateTeam('SID', 'Side')));
    await until(tester, () => c.workspace!.teams.isNotEmpty);
    await tester.pump(const Duration(seconds: 5));
    await golden('welcome_step2_dark');
    nav.go(const TriageTarget('SID'));
    await tester.pumpAndSettle();
    await golden('triage_empty_dark');
    nav.go(const NeedsAttentionTarget());
    await tester.pumpAndSettle();
    await golden('attention_empty_dark');
    nav.go(const TeamIssuesTarget('SID'));
    await tester.pumpAndSettle();
    await golden('issues_empty_dark');
    nav.go(const LibraryTarget('SID'));
    await tester.pumpAndSettle();
    await golden('team_library_empty_dark');
  });
}
