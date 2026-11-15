import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';

import 'support/fixture.dart';

/// The workspace menu on the sidebar's workspace name: switch to a recent workspace, or close this one.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  /// The shell on a copy of the fixture, with a second copy opened before it (so it is a recent workspace). Fixed
  /// folder names: the menu draws their paths.
  Future<({WorkspaceRepository c, Nav nav, String ws, String other})> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final other = copyFixture(fixedName: 'tks_golden_harbor_notes');
    final ws = copyFixture(fixedName: 'tks_golden_orbit_labs');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, other, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    await tester.runAsync(() async {
      await c.open(other);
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
    return (
      c: c,
      nav: nav,
      ws: Directory(ws).resolveSymbolicLinksSync(),
      other: Directory(other).resolveSymbolicLinksSync(),
    );
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 200 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  /// Waits for the search index and lint of a workspace the UI opened. (Their futures belong to the test's fake-async
  /// zone, so they are polled, not awaited in runAsync.)
  Future<void> settle(WidgetTester tester, WorkspaceRepository c) async {
    var done = false;
    unawaited(Future.wait([c.searchSynced, c.problemsReady]).then((_) => done = true));
    await until(tester, () => done);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('the workspace name opens its menu: this workspace, the recent ones to switch to, open, create, close', (
    tester,
  ) async {
    final (:c, :nav, :ws, :other) = await boot(tester);
    expect(find.descendant(of: key('workspace-button'), matching: find.text('Fixture workspace v1')), findsOneWidget);
    await tester.tap(key('workspace-button'));
    await tester.pumpAndSettle();
    expect(key('workspace-menu'), findsOneWidget);
    for (final item in [
      'workspace-settings',
      'workspace-folder',
      'workspace-open',
      'workspace-create',
      'workspace-close',
    ]) {
      expect(key(item), findsOneWidget, reason: item);
    }
    expect(key('switch-$other'), findsOneWidget);
    // A shortcut sits at the right edge of its row, like the menu's other edges.
    final row = tester.getRect(key('workspace-settings'));
    final kbd = tester.getRect(find.descendant(of: key('workspace-settings'), matching: find.byType(TKbd)));
    expect(row.right - kbd.right, lessThanOrEqualTo(ThemeTokens.s3 + 1));
    expect(key('switch-$ws'), findsNothing); // not the open one
    // Lint's result shows at the sidebar's foot: wait for it, so the picture does not depend on timing.
    for (var k = 0; k < 100 && c.problems == null; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/workspace_menu_dark.png'));

    // Nothing is highlighted until an arrow key picks an item; Enter then chooses it (Settings).
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(nav.current, const WorkspaceTarget());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(nav.current, const SettingsTarget());
    expect(key('workspace-menu'), findsNothing);

    // Esc closes it.
    await tester.tap(key('workspace-button'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('workspace-menu'), findsNothing);
    await tester.runAsync(() => c.searchSynced);
    c.dispose();
  });

  testWidgets('switching from the menu opens the other workspace at its Home', (tester) async {
    final (:c, :nav, :ws, :other) = await boot(tester);
    nav.go(const SettingsTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('workspace-button'));
    await tester.pumpAndSettle();
    await tester.tap(key('switch-$other'));
    await until(tester, () => c.root == other && !c.loading);
    expect(nav.current, const WorkspaceTarget());
    expect(key('workspace-menu'), findsNothing);
    await settle(tester, c);
    c.dispose();
  });

  testWidgets('Close workspace returns to the Start view, which offers it again under Recent', (tester) async {
    final (:c, :nav, :ws, :other) = await boot(tester);
    await tester.tap(key('workspace-button'));
    await tester.pumpAndSettle();
    await tester.tap(key('workspace-close'));
    await tester.pumpAndSettle();
    expect(c.root, isNull);
    expect(key('start'), findsOneWidget);
    expect(key('recent-$ws'), findsOneWidget);
    expect(key('recent-$other'), findsOneWidget);

    // Reopening it from Recent lands on its Home.
    await tester.tap(key('recent-$ws'));
    await until(tester, () => c.root == ws && !c.loading);
    expect(key('start'), findsNothing);
    expect(nav.current, const WorkspaceTarget());
    await settle(tester, c);
    c.dispose();
  });
}
