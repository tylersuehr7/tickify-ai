import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/fuzzy.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_app/shell/sidebar.dart';

import 'support/fixture.dart';

void main() {
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path);
  });
  tearDown(() async {
    await c.stopBackgroundWork();
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  test('fuzzy: letters in order, prefix and word starts rank higher', () {
    expect(fuzzyScore('ftw', 'Frontmatter writer'), isNotNull);
    expect(fuzzyScore('xyz', 'Frontmatter writer'), isNull);
    expect(fuzzyScore('front', 'Frontmatter writer')!, greaterThan(fuzzyScore('front', 'Body writer, up front')!));
    expect(fuzzyScore('bw', 'Body writer')!, greaterThan(fuzzyScore('bw', 'about wiring')!));
  });

  test('the index follows replace() (the watcher path)', () async {
    await c.open(ws);
    await c.searchSynced;
    final w = c.workspace!;
    final path = w.issue('ORB-007')!.path;
    c.replace(w.withText(path, w.notes[path]!.text.replaceFirst('## Log', 'quixotic\n\n## Log')));
    await c.searchSynced;
    expect([for (final h in c.search!.search('quixotic')) h.path], [path]);
  });

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await c.open(ws);
      await c.searchSynced;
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

  Future<void> cmdK(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String mode, String text) async {
    await tester.enterText(
      find.descendant(of: find.byKey(ValueKey('palette-$mode')), matching: find.byType(EditableText)),
      text,
    );
    await tester.pumpAndSettle();
  }

  Iterable<String> ids(WidgetTester tester) => find
      .byWidgetPredicate(
        (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('palette-item-'),
      )
      .evaluate()
      .map((e) => (e.widget.key! as ValueKey<String>).value.substring('palette-item-'.length));

  testWidgets('Cmd+K: fuzzy over issues and milestones; an ID goes first; Enter goes there', (tester) async {
    final nav = await pumpShell(tester, const WorkspaceTarget());
    await cmdK(tester);
    expect(find.byKey(const ValueKey('palette-commands')), findsOneWidget);
    await type(tester, 'commands', 'orb-11');
    expect(ids(tester).first, 'issue-ORB-011');
    await type(tester, 'commands', 'engine m1 writers');
    expect(ids(tester).first, 'milestone-P-ORB-001-M1');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M1'));
    expect(find.byKey(const ValueKey('palette-commands')), findsNothing);
    // Esc closes without going anywhere; Cmd+K twice toggles.
    await cmdK(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('palette-commands')), findsNothing);
    expect(nav.current, const MilestoneTarget('P-ORB-001', 'M1'));
  });

  testWidgets('commands apply to the selected issue (Copy ID)', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await pumpShell(tester, const IssueTarget('ORB-011'));
    await cmdK(tester);
    expect(ids(tester).take(2), ['open-issue', 'copy-id']);
    await type(tester, 'commands', 'copy id');
    expect(ids(tester).first, 'copy-id');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(copied, 'ORB-011');
  });

  testWidgets('commands: Issues is the workspace\'s, a pod\'s Issues is a place (Triage is none); the sidebar hides '
      'and shows', (tester) async {
    final nav = await pumpShell(tester, const WorkspaceTarget());
    await cmdK(tester);
    await type(tester, 'commands', 'issues');
    expect(ids(tester), containsAll(['issues-workspace', 'issues-ORB', 'issues-HAR']));
    expect(
      find.descendant(of: find.byKey(const ValueKey('palette-item-issues-ORB')), matching: find.text('Orbit · Issues')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('palette-item-issues-workspace')));
    await tester.pumpAndSettle();
    expect(nav.current, const WorkspaceIssuesTarget());
    // Triage was a place of each pod once: nothing goes there now (the issue in it is still found).
    await cmdK(tester);
    await type(tester, 'commands', 'triage');
    expect(ids(tester).where((id) => id.contains('triage')), isEmpty);
    expect(find.textContaining('· Triage'), findsNothing);
    // The sidebar: hidden from here, and shown again.
    await type(tester, 'commands', 'sidebar');
    expect(ids(tester).first, 'toggle-sidebar');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('palette-item-toggle-sidebar')),
        matching: find.text('Hide sidebar'),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('palette-commands')), findsNothing);
    expect(nav.memory.sidebarCollapsed, isTrue);
    expect(find.byType(Sidebar), findsNothing);
    await cmdK(tester);
    await type(tester, 'commands', 'sidebar');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('palette-item-toggle-sidebar')),
        matching: find.text('Show sidebar'),
      ),
      findsOneWidget,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(nav.memory.sidebarCollapsed, isFalse);
    expect(find.byType(Sidebar), findsOneWidget);
  });

  testWidgets('/ searches full text, grouped by kind; a doc opens on its own page', (tester) async {
    final nav = await pumpShell(tester, const WorkspaceTarget());
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pumpAndSettle();
    await type(tester, 'search', 'foundations');
    final headers = [
      for (final g in ['Issues', 'Milestones', 'Projects', 'Docs'])
        if (find
            .descendant(of: find.byKey(const ValueKey('palette-search')), matching: find.text(g))
            .evaluate()
            .isNotEmpty)
          g,
    ];
    expect(headers, ['Issues', 'Milestones']); // ORB-001 Foundations, then M0 Foundations
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/search_dark.png'));
    await type(tester, 'search', 'frontmatter writer');
    expect(ids(tester), contains('hit-Pods/ORB/Projects/P-ORB-001/Issues/ORB-011.md'));
    await type(tester, 'search', 'design');
    final doc = ids(tester).firstWhere((i) => i.endsWith('Design.md'));
    await tester.tap(find.byKey(ValueKey('palette-item-$doc')));
    await tester.pumpAndSettle();
    expect(nav.current, DocTarget(doc.substring('hit-'.length)));
    expect(find.byKey(const ValueKey('doc')), findsOneWidget);
    expect(find.byKey(const ValueKey('embed-P-ORB-001-M0')), findsOneWidget); // the doc's board embed
  });
}
