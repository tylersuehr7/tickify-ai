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

  test('sidebar rows: the workspace, then Triage, Issues, Projects and Resources for each team, with counts', () async {
    await c.open(ws);
    final rows = sidebarEntries(c.workspace!)
        .map((e) => '${'  ' * e.depth}${e.label}${e.count == null ? '' : ' (${e.count})'}');
    expect(rows, [
      'Fixture workspace v1',
      '  Needs attention (3)',
      '  Problems',
      '  Settings',
      'Harbor',
      '  Triage (0)',
      '  Issues (8)',
      '  Projects (1)',
      '  Resources (0)',
      'Orbit',
      '  Triage (2)',
      '  Issues (17)',
      '  Projects (2)',
      '  Resources (1)',
    ]);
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
        home: Shell(controller: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pump();
    expect(find.text('Orbit'), findsOneWidget);
    // Row 0 is the workspace; J → Needs attention, Problems, Settings, Harbor's Triage (headers skipped), Issues,
    // Projects.
    for (var k = 0; k < 6; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const TeamProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const TeamResourcesTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(nav.current, const TeamProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(nav.current, const TriageTarget('HAR'));
    for (var k = 0; k < 4; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
  });
}
