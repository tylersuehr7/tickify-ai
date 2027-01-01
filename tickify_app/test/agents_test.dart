import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The Agents view, against real files: live and stalled claims, what waits on you, the Log feed.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  var tests = 0;
  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_agents_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    // Noon in New York on Nov 10: ORB-015 and ORB-004 are live; ORB-011 and HAR-004 have run past their pods' TTLs.
    c.clock = Clock.fixed(DateTime.parse('2026-11-10T17:00:00Z'));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
      await c.searchSynced;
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

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 200 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('G then A: who is working, what waits on you, stalled claims, the week\'s Log lines', (tester) async {
    final (:c, :nav, ws: _) = await boot(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pumpAndSettle();
    expect(nav.current, const AgentsTarget());
    expect(key('agents-claim-ORB-015'), findsOneWidget);
    expect(key('agents-claim-ORB-004'), findsOneWidget);
    expect(find.descendant(of: key('agents-stalled'), matching: key('agents-claim-HAR-004')), findsOneWidget);
    expect(key('agents-waiting-ORB-005'), findsOneWidget);
    expect(find.textContaining('Question for Tyler: case-insensitive fallback?', findRichText: true), findsWidgets);
    expect(tester.widget<Text>(key('agents-since-ORB-015')).data, 'for 1h 30m');
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/agents_dark.png'));

    // A row opens its issue.
    await tester.tap(key('agents-waiting-ORB-005'));
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-005'));
    await tester.pump(const Duration(seconds: 31)); // the page's clock

    // The sidebar's Agents tile (a glyph, no text) goes there too; its badge says how many claims are live.
    final tile = sidebarEntries(c.workspace!, now: c.clock.now()).indexWhere((e) => e.tile && e.label == 'Agents');
    expect(find.descendant(of: key('sidebar-$tile'), matching: find.text('Agents')), findsNothing);
    expect(find.descendant(of: key('tile-badge-Agents'), matching: find.text('2')), findsOneWidget); // ORB-015, ORB-004
    await tester.tap(key('sidebar-$tile'));
    await tester.pumpAndSettle();
    expect(nav.current, const AgentsTarget());
    await tester.pump(const Duration(seconds: 31));
  });

  testWidgets('Release frees a stalled claim in the file; ⌘Z puts it back', (tester) async {
    final (:c, :nav, :ws) = await boot(tester);
    nav.go(const AgentsTarget());
    await tester.pumpAndSettle();
    final file = File('$ws/Pods/HAR/Projects/P-HAR-001/Issues/HAR-004.md');
    await tester.ensureVisible(key('agents-release-HAR-004'));
    await tester.pumpAndSettle();
    await tester.tap(key('agents-release-HAR-004'));
    await until(tester, () => key('agents-claim-HAR-004').evaluate().isEmpty);
    expect(file.readAsStringSync(), isNot(contains('claimed_by')));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await until(tester, () => key('agents-claim-HAR-004').evaluate().isNotEmpty);
    expect(file.readAsStringSync(), contains('claimed_by: claude/har-m1-2'));
    await tester.pump(const Duration(seconds: 31));
  });
}
