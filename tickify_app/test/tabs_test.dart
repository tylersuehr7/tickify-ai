import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/main.dart' show windowStart;
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_app/shell/tab_strip.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// Tabs and windows (TIC-001): several pages kept open in one window, and another window on the same workspace.
void main() {
  late String ws, support;
  late WorkspaceRepository c;
  late List<({String? workspace, String? at})> opened;
  late int closed;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
    c = WorkspaceRepository(supportDir: support);
    opened = [];
    closed = 0;
    openWindow = ({workspace, at}) async => opened.add((workspace: workspace, at: at));
    closeWindow = () async => closed++;
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  Future<Nav> pump(WidgetTester tester, {NavTarget at = const WorkspaceTarget()}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
    });
    final nav = Nav()..go(at);
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  Future<void> cmd(WidgetTester tester, LogicalKeyboardKey key, {bool shift = false}) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  Future<void> cmdClick(WidgetTester tester, Finder what) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(what);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  List<String> titles(WidgetTester tester) =>
      tester.widgetList<TabStrip>(find.byType(TabStrip)).expand((s) => s.titles).toList();

  testWidgets('one page: no strip. ⌘T opens a tab on the same page; each tab keeps its place; ⌘W closes it', (
    tester,
  ) async {
    final nav = await pump(tester, at: const PodIssuesTarget('ORB'));
    expect(find.byType(TabStrip), findsNothing);
    await cmd(tester, LogicalKeyboardKey.keyT);
    expect(titles(tester), ['Issues · ORB', 'Issues · ORB']);
    expect(nav.activeTab, 1);
    // The new tab goes somewhere else; the first one stays where it was.
    nav.go(const IssueTarget('ORB-007'));
    await tester.pumpAndSettle();
    expect(titles(tester), ['Issues · ORB', 'ORB-007 ${c.workspace!.issue('ORB-007')!.title}']);
    expect(find.byKey(const ValueKey('issue-main')), findsOneWidget);
    // A click on the first tab shows it; the strip's + opens a third.
    await tester.tap(find.byKey(ValueKey('window-tab-${nav.tabId(0)}')));
    await tester.pumpAndSettle();
    expect(nav.current, const PodIssuesTarget('ORB'));
    expect(find.byKey(const ValueKey('issue-main')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('window-tab-new')));
    await tester.pumpAndSettle();
    expect(nav.tabs, hasLength(3));
    expect(nav.activeTab, 1);
    // ⇧⌘] goes to the next tab, round the end; ⌘1 to the first, ⌘9 to the last.
    await cmd(tester, LogicalKeyboardKey.bracketRight, shift: true);
    expect(nav.activeTab, 2);
    await cmd(tester, LogicalKeyboardKey.bracketRight, shift: true);
    expect(nav.activeTab, 0);
    await cmd(tester, LogicalKeyboardKey.bracketLeft, shift: true);
    expect(nav.activeTab, 2);
    await cmd(tester, LogicalKeyboardKey.digit1);
    expect(nav.activeTab, 0);
    await cmd(tester, LogicalKeyboardKey.digit9);
    expect(nav.activeTab, 2);
    // ⌘W closes the tab shown; a tab's × closes that one; with one left the strip goes.
    await cmd(tester, LogicalKeyboardKey.keyW);
    expect(nav.tabs, hasLength(2));
    await tester.tap(find.byKey(const ValueKey('window-tab-close-0')));
    await tester.pumpAndSettle();
    expect(nav.tabs, hasLength(1));
    expect(find.byType(TabStrip), findsNothing);
    expect(closed, 0);
  });

  testWidgets('⌘-click opens where it goes in a tab behind the page: a sidebar row, an issue row (once)', (
    tester,
  ) async {
    final nav = await pump(tester, at: const PodIssuesTarget('ORB'));
    final pod = find.byKey(const ValueKey('pod-ORB'));
    await cmdClick(tester, find.descendant(of: pod, matching: find.text('Projects')));
    expect(nav.current, const PodIssuesTarget('ORB'));
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const PodProjectsTarget('ORB')]);
    // A plain click after it goes there in this tab, as ever.
    await tester.tap(find.descendant(of: pod, matching: find.text('Library')));
    await tester.pumpAndSettle();
    expect(nav.tabs, [const LibraryTarget('ORB'), const PodProjectsTarget('ORB')]);
    nav.back();
    await tester.pumpAndSettle();
    // An issue row: its issue opens behind, the row is not selected, and a second ⌘-click opens no second tab.
    final row = find.byKey(const ValueKey('row-ORB-007'));
    await tester.ensureVisible(row);
    await cmdClick(tester, row);
    await cmdClick(tester, row);
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const PodProjectsTarget('ORB'), const IssueTarget('ORB-007')]);
    expect(nav.activeTab, 0);
    expect(nav.selection.current, isNot('ORB-007'));
    expect(titles(tester).last, startsWith('ORB-007 '));
  });

  testWidgets('⌘W on the only tab closes the window; ⇧⌘N opens another on this workspace, at this page', (
    tester,
  ) async {
    await pump(tester, at: const IssueTarget('ORB-007'));
    await cmd(tester, LogicalKeyboardKey.keyN, shift: true);
    expect((opened.single.workspace, opened.single.at), (c.root, 'issue:ORB-007'));
    expect(find.byKey(const ValueKey('palette')), findsNothing); // not ⌘N's "New…"
    await cmd(tester, LogicalKeyboardKey.keyW);
    expect(closed, 1);
    // The menu bar's File items ask the same of the window in front.
    final nav = tester.widget<Shell>(find.byType(Shell)).nav;
    debugWindowCommand('newTab');
    await tester.pumpAndSettle();
    expect(nav.tabs, hasLength(2));
    debugWindowCommand('closeTab');
    await tester.pumpAndSettle();
    expect(nav.tabs, hasLength(1));
    debugWindowCommand('newWindow');
    await tester.pumpAndSettle();
    expect(opened, hasLength(2));
  });

  testWidgets('the palette opens and closes tabs and opens a window; golden: three tabs', (tester) async {
    final nav = await pump(tester, at: const PodProjectsTarget('ORB'));
    nav.newTab(target: const IssueTarget('ORB-007'));
    nav.newTab(target: const LibraryTarget(), activate: false);
    await tester.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/window_tabs_dark.png'));
    // The mouse over a tab that is not shown brings up its ×.
    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(find.byKey(ValueKey('window-tab-${nav.tabId(0)}'))));
    await tester.pumpAndSettle();
    await expectLater(find.byType(TabStrip), matchesGoldenFile('goldens/window_tabs_hover_dark.png'));
    await gesture.removePointer();
    await cmd(tester, LogicalKeyboardKey.keyK);
    await tester.enterText(find.byType(EditableText).last, 'tab');
    await tester.pumpAndSettle();
    expect(find.text('Open a new tab'), findsOneWidget);
    expect(find.text('Close this tab'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).last, 'new window');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened.single.at, 'issue:ORB-007');
  });

  test('a window reads what it was started with: the workspace and the page', () {
    expect(windowStart(const []), (another: false, workspace: null, at: null));
    expect(windowStart(const ['--new-window']), (another: true, workspace: null, at: null));
    final w = windowStart(const ['--new-window', '--workspace=/tmp/My Vault', '--at=issue:ORB-007']);
    expect((w.another, w.workspace, w.at), (true, '/tmp/My Vault', const IssueTarget('ORB-007')));
    expect(windowStart(const ['--at=nowhere', '--workspace=']), (another: false, workspace: null, at: null));
  });
}
