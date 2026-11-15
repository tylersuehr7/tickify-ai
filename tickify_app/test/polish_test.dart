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

/// The look and the small product details: type, the header search, tabs and filters, the all-clear state, Triage's
/// status and dates, and dated documents.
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
    testWidgets('Teams is the same grid as Make something: four columns, edge to edge', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const WorkspaceTarget());
      await tester.pumpAndSettle();
      Rect at(String k) => tester.getRect(find.byKey(ValueKey(k)));
      final issue = at('home-new-issue'), project = at('home-new-project');
      // Teams by name: Harbor, then Orbit, under the first two actions.
      final harbor = at('home-team-HAR'), orbit = at('home-team-ORB');
      expect(harbor.left, closeTo(issue.left, .5));
      expect(harbor.width, closeTo(issue.width, .5));
      expect(orbit.left, closeTo(project.left, .5));
      expect(orbit.right, closeTo(project.right, .5));
    });
  });

  group('header', () {
    testWidgets('the search bar is at the top of every page, above its title, wide, and opens the palette', (
      tester,
    ) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TeamProjectsTarget('ORB'));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byKey(const ValueKey('search-bar')));
      final title = tester.getRect(find.text('Projects').last);
      expect(bar.bottom, lessThan(title.top));
      expect(bar.width, 680);
      final canvas = tester.getRect(find.byKey(const ValueKey('canvas')));
      expect(bar.center.dx, closeTo(canvas.center.dx, 1)); // centered over the page
      await tester.tap(find.byKey(const ValueKey('search-bar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('palette-commands')), findsOneWidget);
    });

    testWidgets('lists have no search box of their own: the search bar at the top finds things', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      for (final target in const [
        ProjectTarget('P-ORB-001'),
        TriageTarget('ORB'),
        TeamProjectsTarget('ORB'),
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
        expect(find.byKey(const ValueKey('search-bar')), findsOneWidget, reason: '$target');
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
      File('$dir/README.md').writeAsStringSync('---\ntype: workspace\ntitle: "Clean"\nformat: 1\n---\n\n# Clean\n');
      final (:c, :nav, :ws) = await boot(tester, workspace: dir);
      await tester.runAsync(() async {
        await c.apply(const CreateTeam('CLN', 'Clean'));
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
    testWidgets(
      'a team without the Triage status is offered it; then new Triage issues start in it, with no priority and a date',
      (tester) async {
        final (:c, :nav, :ws) = await boot(tester);
        nav.go(const TriageTarget('HAR'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('triage-status-offer')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('add-triage-status')));
        await until(tester, () => c.workspace!.teams['HAR']!.statuses.first == 'Triage');
        expect(find.byKey(const ValueKey('triage-status-offer')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('triage-quick-add')));
        await tester.enterText(field('triage-quick-add'), 'Login loops');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await until(tester, () => c.workspace!.issues.values.any((i) => i.title == 'Login loops'));
        final i = c.workspace!.issues.values.firstWhere((i) => i.title == 'Login loops');
        expect((i.status, i.priority, i.inTriage), ('Triage', 0, true));
        expect(
          find.descendant(
            of: find.byKey(ValueKey('created-${i.id}')),
            matching: find.text(shortDate(DateTime.now(), DateTime.now())!),
          ),
          findsOneWidget,
        );
        await expectLater(find.byType(Shell), matchesGoldenFile('goldens/triage_status_dark.png'));
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('every Triage row shows when it was created', (tester) async {
      final (:c, :nav, :ws) = await boot(tester);
      nav.go(const TriageTarget('ORB'));
      await tester.pumpAndSettle();
      for (final i in c.workspace!.issues.values.where((i) => i.teamKey == 'ORB' && i.inTriage)) {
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
      const vision = 'Orbit/_Library/Vision.md';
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
      File('$ws/Orbit/_Library/Old.md')
          .writeAsStringSync('---\ncreated: 2024-03-05\nupdated: 2025-01-09\n---\n\n# Old\n');
      final (:c, :nav, ws: _) = await boot(tester, workspace: ws);
      nav.go(const LibraryTarget('ORB'));
      await tester.pumpAndSettle();
      const old = 'Orbit/_Library/Old.md';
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
