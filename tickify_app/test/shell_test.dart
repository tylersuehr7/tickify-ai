import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

import 'support/placeholder_main.dart';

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
    'sidebar rows: the workspace rows, All Pods, then Triage, Issues, Projects and Library for each pod, with counts',
    () async {
      await c.open(ws);
      final rows = sidebarEntries(c.workspace!)
          .map((e) => '${'  ' * e.depth}${e.label}${e.count == null ? '' : ' (${e.count})'}');
      expect(rows, [
        '  Home',
        '  Needs attention (3)',
        '  Agents',
        '  Library (1)',
        '  Triage (1)',
        '  Issues (24)',
        'Harbor',
        '  Triage (0)',
        '  Issues (8)',
        '  Projects (1)',
        '  Library (0)',
        'Orbit',
        '  Triage (1)',
        '  Issues (16)',
        '  Projects (2)',
        '  Library (1)',
      ]);
      // The Library row counts what the Library shows: the pods' unless hidden, the projects' once shown.
      int library({required bool pods, required bool projects}) => sidebarEntries(
        c.workspace!,
        libraryPods: pods,
        libraryProjects: projects,
      ).firstWhere((e) => e.label == 'Library' && e.pod == null).count!;
      expect(library(pods: true, projects: true), 2);
      expect(library(pods: false, projects: true), 0); // projects' are under their pods'
      expect(library(pods: false, projects: false), 0);
    },
  );

  testWidgets('many pods: each a mark and a name, folded but the one on screen; a click opens or folds one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    // A pod's mark sits on the glyph column above it, its name where the names above start.
    final settingsGlyph = tester.getRect(
      find.descendant(of: find.byKey(const ValueKey('sidebar-2')), matching: find.byType(CustomPaint)).first,
    );
    final mark = tester.getRect(find.descendant(of: pod('HAR'), matching: find.byType(PodMark)));
    expect(mark.center.dx, closeTo(settingsGlyph.center.dx, .5));
    expect(tester.getRect(find.text('Harbor')).left, closeTo(tester.getRect(find.text('Agents')).left, .5));
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/sidebar_pods_dark.png'));

    // A click on Harbor opens it; another folds it.
    await tester.tap(find.descendant(of: pod('HAR'), matching: find.text('Harbor')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: pod('HAR'), matching: find.text('Triage')), findsOneWidget);
    await tester.tap(find.descendant(of: pod('HAR'), matching: find.text('Harbor')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: pod('HAR'), matching: find.text('Triage')), findsNothing);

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
    final count = tester.getRect(
      find.descendant(of: find.byKey(const ValueKey('sidebar-1')), matching: find.text('3')),
    ); // Needs attention's count
    expect(plus.right, closeTo(count.right + 2, 2.5));
    // It is the compose mark (a square with a pencil), not the + that makes a pod.
    await expectLater(
      find.byKey(const ValueKey('pod-new-HAR')),
      matchesGoldenFile('goldens/sidebar_pod_compose_dark.png'),
    );
    await gesture.removePointer();
    expect(nav.current, const PodProjectsTarget('ORB')); // folding goes nowhere
  });

  testWidgets('keyboard: J/K move, Enter opens, Esc goes back, G then T opens Triage', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    // Row 0 is the workspace; J → Needs attention, Agents, Library, All Pods' Triage and Issues, Harbor (its header:
    // Enter would fold it), Triage, Issues, Projects.
    for (var k = 0; k < 9; k++) {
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
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(nav.current, const TriageTarget('HAR'));
    // Up past Harbor's header, All Pods' rows, Library, Agents and Needs attention to Home.
    for (var k = 0; k < 7; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
  });
}
