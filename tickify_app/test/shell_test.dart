import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';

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

  test('sidebar rows: the workspace, then Triage, Issues, Projects and Documents for each team, with counts', () async {
    await c.open(ws);
    final rows = sidebarEntries(c.workspace!)
        .map((e) => '${'  ' * e.depth}${e.label}${e.count == null ? '' : ' (${e.count})'}');
    expect(rows, [
      '  Home',
      '  Needs attention (3)',
      '  Agents',
      '  Library (0)',
      '  Problems',
      '  Settings',
      'Harbor',
      '  Triage (0)',
      '  Issues (8)',
      '  Projects (1)',
      '  Documents (0)',
      'Orbit',
      '  Triage (2)',
      '  Issues (17)',
      '  Projects (2)',
      '  Documents (1)',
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
        home: Shell(repository: c, nav: nav, main: placeholderMain),
      ),
    );
    await tester.pump();
    expect(find.text('Orbit'), findsOneWidget);
    // Row 0 is the workspace; J → Needs attention, Agents, Library, Problems, Settings, Harbor's Triage (headers
    // skipped), Issues, Projects.
    for (var k = 0; k < 8; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const TeamProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const TeamDocumentsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(nav.current, const TeamProjectsTarget('HAR'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.pump();
    expect(nav.current, const TriageTarget('HAR'));
    // Up past Settings, Problems, Library, Agents and Needs attention to Home.
    for (var k = 0; k < 6; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
  });
}
