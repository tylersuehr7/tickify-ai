import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/palette.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_app/shell/sidebar.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/placeholder_main.dart';
import 'support/pump.dart';

void main() {
  late String ws, support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
    c = WorkspaceRepository(supportDir: support);
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  test(
    'sidebar rows: the workspace\'s views as five tiles, then Issues, Projects and Library for each pod, with counts',
    () async {
      addTearDown(c.stopBackgroundWork);
      await c.open(ws);
      final entries = sidebarEntries(c.workspace!, now: c.clock.now());
      final rows = entries.map((e) => '${'  ' * e.depth}${e.label}${e.count == null ? '' : ' (${e.count})'}');
      expect(rows, [
        '  Home',
        '  Issues (25)', // the workspace's: every open issue it lists
        '  Library (1)',
        '  Agents',
        '  Needs attention (3)',
        'Harbor',
        '  Issues (8)', // a pod's: its open issues, those in Triage too
        '  Projects (1)',
        '  Library (0)',
        'Orbit',
        '  Issues (17)',
        '  Projects (2)',
        '  Library (1)',
      ]);
      // The workspace's views are the tiles, and only they are; Triage is no row of its own anywhere.
      expect([
        for (final e in entries)
          if (e.tile) e.label,
      ], rows.take(5).map((r) => r.trim().split(' (').first));
      expect(entries.where((e) => e.label == 'Triage' || e.label == 'All Pods'), isEmpty);
      // A tile's badge is what waits there: issues in Triage, live claims (none by now: the fixture's are old),
      // issues in review. Home and the Library have none.
      expect(
        [for (final e in entries.take(5)) (e.label, e.badge)],
        [('Home', null), ('Issues', 1), ('Library', null), ('Agents', 0), ('Needs attention', 3)],
      );
      // While the fixture's claims are live, Agents counts them.
      final agents = sidebarEntries(
        c.workspace!,
        now: DateTime.parse('2026-11-10T17:00:00Z'),
      ).firstWhere((e) => e.label == 'Agents');
      expect((agents.count, agents.badge), (2, 2));
      // The Library row counts what the Library shows: the pods' unless hidden, the projects' once shown.
      int library({required bool pods, required bool projects}) => sidebarEntries(
        c.workspace!,
        now: c.clock.now(),
        libraryPods: pods,
        libraryProjects: projects,
      ).firstWhere((e) => e.label == 'Library' && e.pod == null).count!;
      expect(library(pods: true, projects: true), 2);
      expect(library(pods: false, projects: true), 0); // projects' are under their pods'
      expect(library(pods: false, projects: false), 0);
      // The Issues tile counts what the workspace's Issues lists (Settings › Issues): without the projects' issues,
      // the pods' own (ORB-018 in Triage, ORB-019); without the pods', only the issues in no pod (none here).
      SidebarEntry issues({required bool pods, required bool projects}) => sidebarEntries(
        c.workspace!,
        now: c.clock.now(),
        issuesPods: pods,
        issuesProjects: projects,
      ).firstWhere((e) => e.target == const WorkspaceIssuesTarget());
      expect((issues(pods: true, projects: false).count, issues(pods: true, projects: false).badge), (2, 1));
      expect((issues(pods: false, projects: true).count, issues(pods: false, projects: true).badge), (0, 0));
    },
  );

  testWidgets('many pods: each a mark and a name, folded but the one on screen; a click opens or folds one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      for (final (key, name) in [('CRU', 'Crude Empire'), ('GEM', 'Gem Haul'), ('LOOP', 'Loop Runner')]) {
        await c.apply(CreatePod(key, name));
      }
      await c.problemsReady; // the foot shows lint's result: wait for it, so the picture does not depend on timing
    });
    final nav = Nav()..go(const PodProjectsTarget('ORB'));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pumpAndSettle();
    Finder pod(String key) => find.byKey(ValueKey('pod-$key'));
    // Only Orbit (on screen) is open, its rows showing; the others are one line each.
    expect(find.descendant(of: pod('ORB'), matching: find.text('Projects')), findsOneWidget);
    expect(find.descendant(of: pod('HAR'), matching: find.text('Projects')), findsNothing);
    // The pods' marks sit on one column, and an open pod's rows start (their glyphs) where its name does. The
    // workspace's views above are tiles now: no glyph column of theirs to line up with.
    final entries = sidebarEntries(c.workspace!, now: c.clock.now(), expanded: {'ORB'});
    Finder row(bool Function(SidebarEntry e) test) => find.byKey(ValueKey('sidebar-${entries.indexWhere(test)}'));
    final mark = tester.getRect(find.descendant(of: pod('HAR'), matching: find.byType(PodMark)));
    final orbitMark = tester.getRect(find.descendant(of: pod('ORB'), matching: find.byType(PodMark)));
    expect(mark.center.dx, closeTo(orbitMark.center.dx, .5));
    final projectsGlyph = tester.getRect(
      find.descendant(of: row((e) => e.target == const PodProjectsTarget('ORB')), matching: find.byType(CustomPaint)),
    );
    expect(tester.getRect(find.text('Orbit')).left, closeTo(projectsGlyph.left, .5));
    expect(tester.getRect(find.text('Harbor')).left, closeTo(tester.getRect(find.text('Orbit')).left, .5));
    // Where the rows' counts end (Orbit's Projects: 2), for the new-thing button below.
    final count = tester.getRect(find.descendant(of: pod('ORB'), matching: find.text('2')));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/sidebar_pods_dark.png'));

    // A click on Harbor opens it; another folds it.
    await tester.tap(find.descendant(of: pod('HAR'), matching: find.text('Harbor')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: pod('HAR'), matching: find.text('Issues')), findsOneWidget);
    expect(find.descendant(of: pod('HAR'), matching: find.text('Triage')), findsNothing); // Triage is no row
    await tester.tap(find.descendant(of: pod('HAR'), matching: find.text('Harbor')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: pod('HAR'), matching: find.text('Issues')), findsNothing);

    // Folding the pod on screen leaves a dot on it, saying the page is in there (no counts).
    expect(find.byKey(const ValueKey('pod-here-ORB')), findsNothing);
    await tester.tap(find.descendant(of: pod('ORB'), matching: find.text('Orbit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pod-here-ORB')), findsOneWidget);
    expect(find.descendant(of: pod('ORB'), matching: find.text('2')), findsNothing);
    // Under the pointer, the new-thing button sits at the far right, where the rows' counts end.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.text('Harbor')));
    await tester.pumpAndSettle();
    final plus = tester.getRect(find.byKey(const ValueKey('pod-new-HAR')));
    expect(plus.right, closeTo(count.right + 2, 2.5));
    // It is the compose mark (a square with a pencil), not the + that makes a pod.
    await expectLater(
      find.byKey(const ValueKey('pod-new-HAR')),
      matchesGoldenFile('goldens/sidebar_pod_compose_dark.png'),
    );
    await gesture.removePointer();
    expect(nav.current, const PodProjectsTarget('ORB')); // folding goes nowhere
  });

  testWidgets('keyboard: J/K move, Enter opens, Esc goes back, G then I opens Issues (G then T is gone)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() => c.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pump();
    expect(find.text('Orbit'), findsOneWidget);
    // Row 0 is Home; J → the tiles Issues, Library, Agents and Needs attention, Harbor (its header: Enter would fold
    // it), then its Issues and Projects.
    final entries = sidebarEntries(c.workspace!, now: c.clock.now());
    final projects = entries.indexWhere((e) => e.target == const PodProjectsTarget('HAR'));
    expect(projects, 7);
    for (var k = 0; k < projects; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const PodProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const LibraryTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(nav.current, const PodProjectsTarget('HAR'));
    // Triage is not a place any more: G then T goes nowhere. G then I opens the pod's Issues, where its Triage is.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(nav.current, const PodProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    expect(nav.current, const PodIssuesTarget('HAR'));
    // Up past Harbor's header and the tiles Needs attention, Agents, Library and Issues to Home.
    for (var k = 0; k < entries.indexWhere((e) => e.target == const PodIssuesTarget('HAR')); k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
    // Along the tiles → and ← move as J and K do; on a tile (no pod under the highlight) G then I opens the
    // workspace's Issues.
    for (var k = 0; k < 4; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight); // to the last tile, Needs attention
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const AgentsTarget());
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    expect(nav.current, const WorkspaceIssuesTarget());
  });

  testWidgets('the chrome: five tiles with badges; beside the window\'s buttons a toolbar that folds the sidebar away, '
      'goes back and forward and searches; the canvas runs to the top of the window', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Noon in New York on Nov 10: two of the fixture's claims are live.
    c.clock = Clock.fixed(DateTime.parse('2026-11-10T17:00:00Z'));
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
    });
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pumpAndSettle();
    Finder key(String k) => find.byKey(ValueKey(k));
    Rect rect(String k) => tester.getRect(key(k));

    // The workspace's views are five tiles side by side, in order, each a glyph without its name.
    final tiles = [for (var k = 0; k < 5; k++) rect('sidebar-$k')];
    for (var k = 1; k < 5; k++) {
      expect(tiles[k].top, tiles[0].top);
      expect(tiles[k].left, greaterThan(tiles[k - 1].right));
      expect(tiles[k].width, closeTo(tiles[0].width, .5));
    }
    expect(tiles.first.left, greaterThanOrEqualTo(0));
    expect(tiles.last.right, lessThanOrEqualTo(ThemeTokens.sidebarWidth));
    expect(tiles.last.bottom, lessThan(tester.getRect(find.text('Pods')).top)); // above the pods
    for (final name in ['Home', 'Needs attention', 'Agents', 'Library', 'Issues']) {
      expect(find.descendant(of: key('sidebar-tiles'), matching: find.text(name)), findsNothing);
    }
    // In order: Home, Issues, Library, Agents, Needs attention.
    expect(
      [for (final e in sidebarEntries(c.workspace!, now: c.clock.now()).take(5)) e.label],
      ['Home', 'Issues', 'Library', 'Agents', 'Needs attention'],
    );
    // A badge says what waits there: 1 issue in Triage, 2 agents working, 3 in review; Home and Library have none.
    String badge(String tile) =>
        tester.widget<Text>(find.descendant(of: key('tile-badge-$tile'), matching: find.byType(Text))).data!;
    expect(badge('Needs attention'), '3');
    expect(badge('Agents'), '2');
    expect(badge('Issues'), '1');
    expect(key('tile-badge-Home'), findsNothing);
    expect(key('tile-badge-Library'), findsNothing);
    expect(find.descendant(of: key('sidebar-1'), matching: key('tile-badge-Issues')), findsOneWidget);
    expect(find.descendant(of: key('sidebar-3'), matching: key('tile-badge-Agents')), findsOneWidget);
    expect(find.descendant(of: key('sidebar-4'), matching: key('tile-badge-Needs attention')), findsOneWidget);

    // The toolbar is four buttons beside the window's own, over the top of the sidebar: the one that folds the
    // sidebar away, Back, Forward, search. Each a glyph in a square, with what it is under the pointer.
    const order = ['sidebar-toggle', 'nav-back', 'nav-forward', 'search-button'];
    final toolbar = rect('toolbar'), canvas = rect('canvas');
    expect(toolbar.left, ThemeTokens.windowButtons);
    expect(toolbar.center.dy, closeTo(ThemeTokens.titlebar / 2, .5));
    expect(toolbar.height, 28);
    // It runs from the window's buttons to where the tiles end, its buttons spread evenly: the strip is as far from
    // the sidebar's right edge as the window's buttons (14 in, placed natively) are from its left.
    expect(toolbar.right, tiles.last.right);
    expect(ThemeTokens.sidebarWidth - (rect('search-button').right - 6), closeTo(14, 1), reason: 'the search glyph');
    final gap = rect('nav-back').left - rect('sidebar-toggle').right;
    expect(gap, greaterThanOrEqualTo(8));
    expect(toolbar.bottom, lessThan(tiles.first.top));
    for (final (n, k) in order.indexed) {
      expect(find.descendant(of: key('toolbar'), matching: key(k)), findsOneWidget);
      expect(find.descendant(of: key('canvas'), matching: key(k)), findsNothing);
      expect(find.descendant(of: find.byType(Sidebar), matching: key(k)), findsNothing);
      expect(rect(k).size, const Size(28, 28), reason: k);
      expect(rect(k).top, toolbar.top, reason: k);
      expect(rect(k).left, closeTo(n == 0 ? toolbar.left : rect(order[n - 1]).right + gap, .01), reason: k);
      expect(
        find.descendant(of: key(k), matching: find.byType(Text)),
        findsNothing,
        reason: k,
      );
    }
    expect(rect('search-button').right, toolbar.right);
    TTooltip tip(String k) => tester.widget<TTooltip>(find.descendant(of: key(k), matching: find.byType(TTooltip)));
    expect(
      [for (final k in order) (tip(k).message, tip(k).shortcut)],
      [('Hide sidebar', '⌘\\'), ('Back', '⌘['), ('Forward', '⌘]'), ('Search or run a command', '⌘K')],
    );
    // With the search out of the way the canvas runs to the top of the window: the same margin as at its foot.
    expect(canvas.top, ThemeTokens.canvasInset);
    expect(canvas.left, ThemeTokens.sidebarWidth);
    expect(canvas.right, 1200 - ThemeTokens.canvasInset);
    expect(canvas.bottom, 800 - ThemeTokens.canvasInset);

    // A tile opens its view; the arrows go back and forward (and nowhere while there is nowhere to go).
    await tester.tap(key('nav-back'));
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
    await tester.tap(key('sidebar-1'));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceIssuesTarget());
    await tester.tap(key('nav-forward'));
    await tester.pump();
    expect(nav.current, const WorkspaceIssuesTarget());
    await tester.tap(key('nav-back'));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceTarget());
    await tester.tap(key('nav-forward'));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceIssuesTarget());
    // The search button opens the palette.
    expect(find.byType(Palette), findsNothing);
    await tester.tap(key('search-button'));
    await tester.pumpAndSettle();
    expect(find.byType(Palette), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Palette), findsNothing);

    // A tap on the first button folds the sidebar away: once it has slid out it is gone, and the canvas has its
    // room. The toolbar stays where it was, so the canvas starts below it now.
    final toggle = rect('sidebar-toggle');
    expect(find.byType(Sidebar), findsOneWidget);
    await tester.tap(key('sidebar-toggle'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(Sidebar), findsOneWidget); // on its way out
    expect(rect('canvas').left, inExclusiveRange(ThemeTokens.canvasInset, ThemeTokens.sidebarWidth));
    expect(rect('canvas').top, inExclusiveRange(ThemeTokens.canvasInset, ThemeTokens.titlebar));
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsNothing);
    expect(key('sidebar-0'), findsNothing);
    expect(nav.memory.sidebarCollapsed, isTrue);
    expect(rect('canvas').left, ThemeTokens.canvasInset);
    expect(rect('canvas').right, canvas.right);
    expect(rect('canvas').width, canvas.width + ThemeTokens.sidebarWidth - ThemeTokens.canvasInset);
    expect(rect('canvas').top, ThemeTokens.titlebar);
    expect(rect('canvas').bottom, canvas.bottom);
    expect(rect('toolbar'), toolbar);
    expect(rect('toolbar').bottom, lessThanOrEqualTo(rect('canvas').top));
    expect(rect('sidebar-toggle'), toggle);
    expect(tip('sidebar-toggle').message, 'Show sidebar');
    for (final k in order) {
      expect(find.descendant(of: key('toolbar'), matching: key(k)), findsOneWidget);
    }
    expect(nav.current, const WorkspaceIssuesTarget()); // folding goes nowhere
    // Back still works from there.
    await tester.tap(key('nav-back'));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceTarget());
    await tester.tap(key('nav-forward'));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceIssuesTarget());
    // A second tap brings it back, as it was.
    await tester.tap(key('sidebar-toggle'));
    await tester.pumpAndSettle();
    expect(find.byType(Sidebar), findsOneWidget);
    expect(nav.memory.sidebarCollapsed, isFalse);
    expect(rect('canvas'), canvas);
    expect(rect('toolbar'), toolbar);
    expect(rect('sidebar-toggle'), toggle);
    expect([for (var k = 0; k < 5; k++) rect('sidebar-$k')], tiles);
  });
}
