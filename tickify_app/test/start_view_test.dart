import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';

import 'support/fixture.dart';

/// The Start view: what the app shows until a workspace is open.
void main() {
  final temps = <String>[];
  final pickFolder0 = pickFolder, pickNewFolder0 = pickNewFolder;
  tearDown(() {
    pickFolder = pickFolder0;
    pickNewFolder = pickNewFolder0;
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  String temp([String prefix = 'tks_start_']) {
    final d = Directory.systemTemp.createTempSync(prefix).resolveSymbolicLinksSync();
    temps.add(d);
    return d;
  }

  Future<({WorkspaceRepository c, Nav nav})> boot(WidgetTester tester, {String? open, String? support}) async {
    tester.view.physicalSize = const Size(1440, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = WorkspaceRepository(supportDir: support ?? temp('tks_support_'))..userName = 'Tyler';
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

  testWidgets('with nothing open: the Start view alone, no sidebar and no search button', (tester) async {
    await boot(tester);
    expect(key('start'), findsOneWidget);
    expect(key('sidebar-list'), findsNothing);
    expect(key('search-button'), findsNothing);
    expect(key('read-only'), findsNothing, reason: 'no folder, so nothing to warn about');
    expect(find.text('TickifyAI'), findsOneWidget);
    expect(key('start-open'), findsOneWidget);
    expect(key('start-create'), findsOneWidget);
    expect(key('start-settings'), findsOneWidget);
  });

  testWidgets('Open a workspace opens the folder chosen, into the shell; it is then a recent workspace', (
    tester,
  ) async {
    final ws = copyFixture();
    temps.add(ws);
    final support = temp('tks_support_');
    pickFolder = () async => ws;
    final (:c, :nav) = await boot(tester, support: support);
    await tester.tap(key('start-open'));
    await until(tester, () => c.workspace != null && !c.loading);
    expect(key('start'), findsNothing);
    expect(key('sidebar-list'), findsOneWidget);
    expect(key('search-button'), findsOneWidget);
    expect(c.recents.roots(), [c.root]);
  });

  testWidgets('Create a workspace makes the folder a workspace named after it, then asks for its first pod', (
    tester,
  ) async {
    final dir = p.join(temp(), 'Side Projects');
    pickNewFolder = () async => dir;
    final (:c, :nav) = await boot(tester);
    await tester.tap(key('start-create'));
    await until(tester, () => key('new-pod').evaluate().isNotEmpty);
    expect(
      File('$dir/README.md').readAsStringSync(),
      startsWith('---\ntype: workspace\ntitle: "Side Projects"\nformat: 2\n'),
    );
    expect(c.workspace!.info.writable, isTrue);
    expect(key('start'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a folder that isn\'t a workspace: one short banner and one button; no search button', (tester) async {
    final dir = temp();
    File('$dir/Ideas.md').writeAsStringSync('# Ideas\n');
    await boot(tester, open: dir);
    expect(key('start'), findsOneWidget);
    expect(key('search-button'), findsNothing);
    expect(key('sidebar-list'), findsNothing);
    final banner = key('read-only');
    expect(
      find.descendant(
        of: banner,
        matching: find.textContaining('${p.basename(dir)} isn\'t a TickifyAI workspace yet.', findRichText: true),
      ),
      findsOneWidget,
    );
    await tester.tap(key('banner-init'));
    await tester.pumpAndSettle();
    expect(key('init-workspace'), findsOneWidget);
  });

  testWidgets('Settings opens from the Start view (appearance and about) and Back or Esc returns', (tester) async {
    await boot(tester);
    await tester.tap(key('start-settings'));
    await tester.pumpAndSettle();
    expect(key('start-settings-page'), findsOneWidget);
    expect(key('section-Appearance'), findsOneWidget);
    expect(key('section-Workflow'), findsNothing);
    await tester.tap(key('start-back'));
    await tester.pumpAndSettle();
    expect(key('start-settings-page'), findsNothing);
    // ⌘, and Esc.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(key('start-settings-page'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('start-settings-page'), findsNothing);
  });

  testWidgets('recent workspaces reopen with a click and can be forgotten', (tester) async {
    final ws = copyFixture();
    temps.add(ws);
    final support = temp('tks_support_');
    final seed = WorkspaceRepository(supportDir: support);
    await tester.runAsync(() => seed.open(ws));
    final root = seed.root!;
    final (:c, :nav) = await boot(tester, support: support);
    expect(key('recent-$root'), findsOneWidget);
    await tester.tap(key('recent-$root'));
    await until(tester, () => c.workspace != null && !c.loading);
    expect(key('sidebar-list'), findsOneWidget);
    c.recents.forget(root);
    expect(c.recents.roots(), isEmpty);
  });

  test('only workspaces become recent; a plain folder does not', () async {
    final support = temp('tks_support_');
    final plain = temp();
    final c = WorkspaceRepository(supportDir: support);
    await c.open(plain);
    await c.searchSynced; // the search index writes in the background: done before the folder is cleaned up
    expect(c.recents.roots(), isEmpty);
    expect(c.recents.last(), plain, reason: 'it still reopens next time');
    final made = p.join(temp(), 'Fresh');
    expect(await c.createWorkspace(made), isNull);
    await c.searchSynced;
    expect(c.recents.roots(), [made]);
    // A workspace already: just opened.
    expect(await c.createWorkspace(made), isNull);
    await c.searchSynced;
    expect(File('$made/README.md').readAsStringSync().split('type: workspace').length, 2);
    expect(await c.createWorkspace('$made/README.md'), contains('is a file'));
  });

  testWidgets('goldens: the Start view, with a recent workspace and with a plain folder open', (tester) async {
    // Paths are drawn: the same every run (a random temp name draws differently).
    final fixed = Directory('${Directory.systemTemp.path}/tks_golden_start');
    if (fixed.existsSync()) fixed.deleteSync(recursive: true);
    final ws = Directory(copyFixture()).renameSync(fixed.path).path;
    temps.add(ws);
    final support = temp('tks_support_');
    await tester.runAsync(() => WorkspaceRepository(supportDir: support).open(ws));
    await boot(tester, support: support);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/start_dark.png'));
    final plain = Directory('${Directory.systemTemp.path}/Ideas');
    if (plain.existsSync()) plain.deleteSync(recursive: true);
    plain.createSync();
    temps.add(plain.path);
    File('${plain.path}/Ideas.md').writeAsStringSync('# Ideas\n');
    await boot(tester, open: plain.path);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/start_folder_dark.png'));
  });
}
