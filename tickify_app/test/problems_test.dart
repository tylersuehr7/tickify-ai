import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

void main() {
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path)..lintDelay = Duration.zero;
  });
  tearDown(() async {
    await c.problemsReady;
    await c.stopBackgroundWork();
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  test('lint runs in the background after open and follows changes on disk', () async {
    // The fixture's claims go stale with time: lint at the instant its documented problems are for.
    c.clock = Clock.fixed(fixtureNow);
    await c.open(ws);
    expect(c.problems, isNull);
    await c.problemsReady;
    final expected = lint(await loadWorkspace(LocalFs(ws)), now: fixtureNow);
    expect(
      c.problems!.map((p) => '${p.path}:${p.code}').toList()..sort(),
      expected.map((p) => '${p.path}:${p.code}').toList()..sort(),
    );
    // vault-v2 lints with its two documented stale claims, and nothing else.
    expect(c.problems!.map((p) => p.code).toSet(), {'claim-stale'});
    expect(c.problems, hasLength(2));
    // An agent writes an unknown status; the watcher calls replace().
    final w = c.workspace!;
    final path = w.issue('ORB-007')!.path;
    final text = File('$ws/$path').readAsStringSync().replaceFirst('status: Todo', 'status: Doing');
    File('$ws/$path').writeAsStringSync(text);
    c.replace(w.withText(path, text));
    await c.problemsReady;
    expect(c.problems!.where((p) => p.code == 'status-unknown').map((p) => p.path), [path]);
  });

  Future<Nav> pumpShell(WidgetTester tester, NavTarget at, {String? folder}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await c.open(folder ?? ws);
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

  testWidgets('the Problems view lists lint results by file; fixable problems have an enabled Fix button (TAI-058)', (
    tester,
  ) async {
    // vault-v2 lints clean: break two files (an unknown status has no fix; a wrong H1 has one).
    for (final (id, from, to) in [
      ('ORB-007', 'status: Todo', 'status: Doing'),
      ('ORB-007', '# ORB-007 ', '# ORB-007 Not '),
      ('HAR-002', '# HAR-002 ', '# HAR-002 Not '),
    ]) {
      final f = Directory(ws).listSync(recursive: true).whereType<File>().firstWhere((f) => f.path.endsWith('/$id.md'));
      f.writeAsStringSync(f.readAsStringSync().replaceFirst(from, to));
    }
    final nav = await pumpShell(tester, const ProblemsTarget());
    final problems = c.problems!;
    final list = find.descendant(of: find.byKey(const ValueKey('problems')), matching: find.byType(Scrollable)).first;
    expect(problems, isNotEmpty);
    expect(find.text('Problems (${problems.length})'), findsNothing);
    // At the sidebar's foot: a red pill with the count.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sidebar-problems')),
        matching: find.text('${problems.length} ${problems.length == 1 ? 'problem' : 'problems'}'),
      ),
      findsOneWidget,
    );
    final fixable = problems.firstWhere((p) => p.fix != null);
    final row = find.byKey(ValueKey('problem-${fixable.path}-${fixable.code}-${fixable.line}'));
    await tester.ensureVisible(row);
    final fix = find.descendant(of: row, matching: find.byType(TButton));
    expect(tester.widget<TButton>(fix).onPressed, isNotNull);
    final unfixable = problems.where((p) => p.fix == null).firstOrNull;
    if (unfixable != null) {
      final r = find.byKey(ValueKey('problem-${unfixable.path}-${unfixable.code}-${unfixable.line}'));
      await tester.ensureVisible(r);
      expect(find.descendant(of: r, matching: find.byType(TButton)), findsNothing);
    }
    await tester.scrollUntilVisible(
      find.byKey(ValueKey('problems-file-${problems.first.path}')),
      -200,
      scrollable: list,
    );
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/problems_dark.png'));
    // A file header opens the note.
    final issueProblem = problems.firstWhere((p) => c.workspace!.notes[p.path]?.kind == NoteKind.issue);
    final header = find.byKey(ValueKey('problems-file-${issueProblem.path}'));
    await tester.scrollUntilVisible(header, 200, scrollable: list);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(nav.current, isA<IssueTarget>());
  });

  testWidgets('a writable workspace has no banner', (tester) async {
    await pumpShell(tester, const WorkspaceTarget());
    expect(find.byKey(const ValueKey('read-only')), findsNothing);
  });

  testWidgets('a folder that is not a workspace opens on the Start view, offering to make it one', (tester) async {
    File('$ws/README.md').deleteSync();
    await pumpShell(tester, const WorkspaceTarget());
    expect(find.byKey(const ValueKey('read-only')), findsOneWidget);
    expect(find.textContaining('isn\'t a TickifyAI workspace yet', findRichText: true), findsOneWidget);
    expect(find.byKey(const ValueKey('banner-init')), findsOneWidget);
  });

  testWidgets('a newer format opens read-only and says to update', (tester) async {
    // The golden draws the workspace's folder name (the path bar): the same one every run.
    Directory(ws).deleteSync(recursive: true);
    ws = copyFixture(fixedName: 'tks_golden_read_only');
    final readme = File('$ws/README.md');
    readme.writeAsStringSync(readme.readAsStringSync().replaceFirst(RegExp(r'format: \d+'), 'format: 3'));
    await pumpShell(tester, const WorkspaceTarget());
    expect(find.textContaining('update TickifyAI'), findsOneWidget);
    expect(find.byKey(const ValueKey('banner-convert')), findsNothing);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/read_only_dark.png'));
  });

  testWidgets('an older format opens read-only and offers to convert a copy', (tester) async {
    final readme = File('$ws/README.md');
    readme.writeAsStringSync(readme.readAsStringSync().replaceFirst(RegExp(r'format: \d+'), 'format: 1'));
    await pumpShell(tester, const WorkspaceTarget());
    expect(c.workspace!.info.canConvert, isTrue);
    expect(find.byKey(const ValueKey('read-only')), findsOneWidget);
    expect(find.byKey(const ValueKey('banner-convert')), findsOneWidget);
    expect(find.textContaining('update TickifyAI'), findsNothing);
  });
}
