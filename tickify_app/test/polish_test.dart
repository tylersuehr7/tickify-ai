import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/dates.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The look and the small product details: type, the toolbar's search, tabs and filters, the all-clear state,
/// Triage's status and dates, and dated documents.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<({WorkspaceRepository c, Nav nav, String ws})> boot(WidgetTester tester, {String? workspace}) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = workspace ?? copyFixture();
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps
      ..add(ws)
      ..add(support);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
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
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50)); // the test clock too: a write may wait on a timer
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened');
  }

  Finder field(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  group('type', () {
    test('Inter for text, Inter Display for titles, with the line height split evenly around the glyphs', () {
      for (final t in [ThemeTokens.dark, ThemeTokens.light]) {
        expect(t.body.fontFamily, 'Inter');
        expect(t.body.leadingDistribution, TextLeadingDistribution.even);
        expect(t.small.leadingDistribution, TextLeadingDistribution.even);
        expect(t.title.fontFamily, 'InterDisplay');
      }
    });

    test('the fonts are bundled, with their license', () {
      for (final f in [
        'Inter-Regular',
        'Inter-Medium',
        'Inter-SemiBold',
        'Inter-Bold',
        'InterDisplay-SemiBold',
        'InterDisplay-Bold', //
      ]) {
        expect(File('assets/fonts/$f.ttf').lengthSync(), greaterThan(100000), reason: f);
      }
      expect(File('assets/fonts/Inter-LICENSE.txt').readAsStringSync(), contains('SIL Open Font License'));
      expect(File('pubspec.yaml').readAsStringSync(), contains('family: InterDisplay'));
    });
  });

  group('home', () {
    testWidgets('Pods is the same grid as Make something: four columns, edge to edge', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      Rect at(String k) => tester.getRect(find.byKey(ValueKey(k)));
      final issue = at('home-new-issue'), project = at('home-new-project');
      // Pods by name: Harbor, then Orbit, under the first two actions.
      final harbor = at('home-pod-HAR'), orbit = at('home-pod-ORB');
      expect(harbor.left, closeTo(issue.left, .5));
      expect(harbor.width, closeTo(issue.width, .5));
      expect(orbit.left, closeTo(project.left, .5));
      expect(orbit.right, closeTo(project.right, .5));
    });
  });

  group('header', () {
    testWidgets('search is a button in the toolbar beside the window\'s buttons, on every page; the page runs to the '
        'top of the window; the button opens the palette', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      final search = tester.getRect(find.byKey(const ValueKey('search-button')));
      // The last of the toolbar's buttons, after Forward: a glyph in a square, no words in it.
      final toolbar = tester.getRect(find.byKey(const ValueKey('toolbar')));
      final canvas = tester.getRect(find.byKey(const ValueKey('canvas')));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('toolbar')),
          matching: find.byKey(const ValueKey('search-button')),
        ),
        findsOneWidget,
      );
      expect((search.width, search.height), (28, 28));
      expect(search.left, greaterThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('nav-forward'))).right));
      expect(search.right, toolbar.right);
      expect(search.center.dy, closeTo(toolbar.center.dy, 1));
      expect(toolbar.left, ThemeTokens.windowButtons);
      expect(toolbar.center.dy, closeTo(ThemeTokens.titlebar / 2, 1));
      expect(
        find.descendant(of: find.byKey(const ValueKey('search-button')), matching: find.byType(Text)),
        findsNothing,
      );
      expect(
        tester
            .widget<TTooltip>(
              find.descendant(of: find.byKey(const ValueKey('search-button')), matching: find.byType(TTooltip)),
            )
            .message,
        'Search or run a command',
      );
      // It is over the sidebar, not the page: the canvas has the window's whole height, the same margin at its top
      // as at its foot, and the page's title is beside the toolbar, not under it.
      expect(toolbar.right, lessThanOrEqualTo(canvas.left));
      expect(canvas.top, ThemeTokens.canvasInset);
      expect(tester.view.physicalSize.height / tester.view.devicePixelRatio - canvas.bottom, ThemeTokens.canvasInset);
      final title = tester.getRect(
        find.descendant(of: find.byKey(const ValueKey('canvas')), matching: find.text('Projects')).first,
      );
      expect(title.left, greaterThan(toolbar.right));
      expect(title.top, lessThan(ThemeTokens.titlebar + 40));
      await tester.tap(find.byKey(const ValueKey('search-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('palette-commands')), findsOneWidget);
    });

    testWidgets('lists have no search box of their own: the search button at the top finds things', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final target in const [
        ProjectTarget('P-ORB-001'),
        PodIssuesTarget('ORB'),
        PodProjectsTarget('ORB'),
        LibraryTarget('ORB'),
        MilestoneTarget('P-ORB-001', 'M1'),
      ]) {
        nav.go(target);
        await tester.pumpAndSettle();
        if (target is MilestoneTarget) {
          await tester.tap(find.byKey(const ValueKey('tab-Issues')));
          await tester.pumpAndSettle();
        }
        expect(find.byType(TInput), findsNothing, reason: '$target');
        expect(find.byKey(const ValueKey('search-button')), findsOneWidget, reason: '$target');
      }
    });

    testWidgets('filters are pills that light up; List and Board are a segmented control', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      bool active(String label) => tester.widget<TFilterChip>(find.byKey(ValueKey('filter-$label'))).active;
      expect(active('Ready'), isFalse);
      await tester.tap(find.byKey(const ValueKey('filter-Ready')));
      await tester.pumpAndSettle();
      expect(active('Ready'), isTrue);
      await tester.tap(find.byKey(const ValueKey('segment-Board')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('column-Todo')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('segment-List')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('column-Todo')), findsNothing);
    });

    testWidgets('tabs are pills with count badges; the milestone page uses the same tabs', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const ProjectTarget('P-ORB-001'));
      await tester.pumpAndSettle();
      expect(find.byType(TPillTabs), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(const ValueKey('tab-Milestones')), matching: find.text('2')),
        findsOneWidget,
      );
      nav.go(const MilestoneTarget('P-ORB-001', 'M1'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tab-Issues')));
      await tester.pumpAndSettle();
      expect(nav.memory.pageTabs['milestone:P-ORB-001:M1'], 'Issues');
    });
  });

  group('problems', () {
    testWidgets('no problems: the all-clear illustration, not a bare line', (tester) async {
      final dir = Directory.systemTemp.createTempSync('tks_clean_').path;
      File('$dir/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Clean"\nformat: 2\n---\n\n# Clean\n');
      File('$dir/$agentGuidePath').writeAsStringSync(withAgentGuide(null));
      final (:c, :nav, :ws) = await boot(tester, workspace: dir);
      await tester.runAsync(() async {
        await c.apply(const CreatePod('CLN', 'Clean'));
        await c.reload();
        await c.problemsReady;
      });
      nav.go(const ProblemsTarget());
      await until(tester, () => c.problems != null);
      expect(c.problems, isEmpty);
      expect(find.byKey(const ValueKey('all-clear')), findsOneWidget);
      expect(find.text('All clear'), findsOneWidget);
      await expectLater(find.byType(Shell), matchesGoldenFile('goldens/all_clear_dark.png'));
      await tester.runAsync(() => c.search!.close());
    });
  });

  group('triage', () {
    testWidgets('every pod has the Triage status: new Triage issues start in it, with no priority and a date', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('HAR'));
      await tester.pumpAndSettle();
      expect(c.workspace!.pods['HAR']!.statuses.first, 'Triage');
      expect(find.byKey(const ValueKey('triage-status-offer')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('issue-quick-add')));
      await tester.enterText(field('issue-quick-add'), 'Login loops');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Login loops'));
      final i = c.workspace!.issues.values.firstWhere((i) => i.title == 'Login loops');
      expect((i.status, i.priority, i.inTriage), ('Triage', 0, true));
      // In the list it is under Triage, the first status; with the Triage filter on it is all there is.
      expect(
        tester.getRect(find.byKey(const ValueKey('group-status:Triage'))).top,
        lessThan(tester.getRect(find.byKey(ValueKey('row-${i.id}'))).top),
      );
      await tester.tap(find.byKey(const ValueKey('filter-Triage')));
      await tester.pumpAndSettle();
      expect(find.text('Harbor · 1 issue'), findsOneWidget);
      expect(find.byKey(ValueKey('row-${i.id}')), findsOneWidget);
      await expectLater(find.byType(Shell), matchesGoldenFile('goldens/triage_status_dark.png'));
      // And the row says when it was created (as every row of the Triage page did).
      expect(
        find.descendant(
          of: find.byKey(ValueKey('created-${i.id}')),
          matching: find.text(shortDate(DateTime.now(), DateTime.now())!),
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('every Triage row shows when it was created', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const PodIssuesTarget('ORB'));
      await tester.pumpAndSettle();
      // Triage is the pod's Issues with the Triage filter on.
      await tester.tap(find.byKey(const ValueKey('filter-Triage')));
      await tester.pumpAndSettle();
      for (final i in c.workspace!.issues.values.where((i) => i.podKey == 'ORB' && i.inTriage)) {
        expect(find.byKey(ValueKey('row-${i.id}')), findsOneWidget, reason: i.id);
        final created = parseDate(i.note.string('created'));
        expect(
          find.descendant(
            of: find.byKey(ValueKey('created-${i.id}')),
            matching: find.text(shortDate(created, DateTime.now())!),
          ),
          findsOneWidget,
          reason: i.id,
        );
      }
    });
  });

  group('resources', () {
    testWidgets('a document row is its title, status, version and dates: no preview of its text', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      const vision = 'Pods/ORB/Library/Vision.md';
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-$vision')), matching: find.text('Vision')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-status-$vision')), matching: find.text('Draft')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-version-$vision')), matching: find.text('1.0')),
        findsOneWidget,
      );
      expect(find.textContaining('Read every vault'), findsNothing); // its first line, once shown as a preview
      expect(find.text('Created'), findsOneWidget);
      expect(find.text('Updated'), findsOneWidget);
      // No dates in its frontmatter: the file's own (just copied, so today).
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-updated-$vision')), matching: find.text('Today')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('library-created-$vision')),
          matching: find.text(shortDate(DateTime.now(), DateTime.now())!),
        ),
        findsOneWidget,
      );
    });

    testWidgets('frontmatter dates win over the file\'s', (tester) async {
      final ws = copyFixture();
      File('$ws/Pods/ORB/Library/Old.md')
          .writeAsStringSync('---\ncreated: 2024-03-05\nupdated: 2025-01-09\n---\n\n# Old\n');
      final (:c, :nav, ws: _) = await boot(tester, workspace: ws);
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      const old = 'Pods/ORB/Library/Old.md';
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-created-$old')), matching: find.text('Mar 5, 2024')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: find.byKey(const ValueKey('library-updated-$old')), matching: find.text('Jan 9, 2025')),
        findsOneWidget,
      );
    });
  });

  group('dates', () {
    final now = DateTime(2026, 11, 11, 15);
    test('short: month and day, with the year only when it is not this one', () {
      expect(shortDate(DateTime(2026, 11, 10), now), 'Nov 10');
      expect(shortDate(DateTime(2025, 2, 3), now), 'Feb 3, 2025');
      expect(shortDate(null, now), isNull);
    });
    test('relative for the last week', () {
      expect(relativeDate(DateTime(2026, 11, 11, 1), now), 'Today');
      expect(relativeDate(DateTime(2026, 11, 10, 23), now), 'Yesterday');
      expect(relativeDate(DateTime(2026, 11, 7), now), '4 days ago');
      expect(relativeDate(DateTime(2026, 10, 1), now), 'Oct 1');
    });
    test('parsed from frontmatter', () {
      expect(parseDate('2026-11-11'), DateTime(2026, 11, 11));
      expect(parseDate('soon'), isNull);
    });
  });

  testWidgets('the Triage glyph: a disc with opposing arrows', (tester) async {
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [StatusIcon('Triage', size: 48), SizedBox(width: 12), StatusIcon('Backlog', size: 48)],
          ),
        ),
      ),
    );
    await expectLater(find.byType(Row), matchesGoldenFile('goldens/triage_glyph.png'));
  });
}
