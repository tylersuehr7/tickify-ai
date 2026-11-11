import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/state/controller.dart';
import 'package:tickify_app/state/nav.dart';
import 'package:tickify_app/views/shell.dart';
import 'package:tickify_app/views/sidebar.dart';

import 'controller_test.dart' show copyFixture;

void main() {
  late String ws, support;
  late WorkspaceController c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
    c = WorkspaceController(supportDir: support);
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  test(
    'sidebar rows: workspace, teams with Triage, Projects and Resources, projects and milestones, with counts',
    () async {
      await c.open(ws);
      final rows = sidebarEntries(c.workspace!)
          .map((e) => '${'  ' * e.depth}${e.label}${e.count == null ? '' : ' (${e.count})'}');
      expect(rows, [
        'Fixture workspace v1',
        '  Problems',
        'Harbor',
        '  Triage (0)',
        '  Projects (1)',
        '  Resources (0)',
        '    P-HAR-001 Portal (8)',
        '      M1 Onboarding (4)',
        '      M2 Queue (4)',
        'Orbit',
        '  Triage (2)',
        '  Projects (2)',
        '  Resources (2)',
        '    P-ORB-001 Engine (11)',
        '      M0 Foundations (7)',
        '      M1 Writers (4)',
        '    P-ORB-002 Docs (4)',
        '      M1 Guides (4)',
      ]);
    },
  );

  testWidgets('keyboard: J/K move, Enter opens, Esc goes back, G then T opens Triage', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => c.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(controller: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pump();
    expect(find.text('Orbit'), findsOneWidget);
    // Row 0 is the workspace; J → Problems, Harbor's Triage (headers are skipped), Projects, Resources, Portal.
    for (var k = 0; k < 5; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const ProjectTarget('P-HAR-001'));
    expect(find.text('P-HAR-001'), findsOneWidget); // the main area's title
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const MilestoneTarget('P-HAR-001', 'M1'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(nav.current, const ProjectTarget('P-HAR-001'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(nav.current, const TriageTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
  });
}
