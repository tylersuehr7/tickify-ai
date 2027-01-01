import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'picker_test.dart' show Recorder, filesOf;
import 'support/fixture.dart';
import 'support/pump.dart';

final goldens = '${Directory.current.path}/../tickify_core/test/goldens/creates';
final cli = '${Directory.current.path}/../build/tickify';

void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });
  String temp(String Function() make) {
    final t = make();
    temps.add(t);
    return t;
  }

  String support() => temp(() => Directory.systemTemp.createTempSync('tks_support_').path);

  testWidgets('C opens the create dialog with the view\'s defaults; the files match the create goldens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = temp(copyFixture);
    final rec = Recorder(support());
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    Future<void> open(NavTarget at) async {
      nav.go(at);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('create')), findsOneWidget);
    }

    Future<void> title(String t) async {
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('create-title')), matching: find.byType(EditableText)),
        t,
      );
      await tester.pumpAndSettle();
    }

    Future<void> pick(String chip, String text, {bool multi = false}) async {
      await tester.tap(find.byKey(ValueKey('create-$chip')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        text,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      if (multi) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape); // closes the picker, not the dialog
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('create')), findsOneWidget);
    }

    Future<Edit> create() async {
      rec.edits.clear();
      await tester.showKeyboard(
        find.descendant(of: find.byKey(const ValueKey('create-title')), matching: find.byType(EditableText)),
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(rec.edits, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); // the recorder refused it, so the dialog is still open
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('create')), findsNothing);
      return rec.edits.single;
    }

    Finder chip(String chip, String text) =>
        find.descendant(of: find.byKey(ValueKey('create-$chip')), matching: find.text(text));

    // From a pod's Issues: one of the pod's own issues (no project, so it starts in Triage).
    await open(const PodIssuesTarget('ORB'));
    expect(find.descendant(of: find.byKey(const ValueKey('create')), matching: find.text('New issue')), findsOneWidget);
    expect(chip('pod', 'Orbit'), findsOneWidget);
    expect(chip('project', 'No project'), findsOneWidget);
    expect(chip('milestone', 'Milestone: none without a project'), findsOneWidget);
    await title('Idea: offline sync');
    await pick('priority', 'Low');
    await pick('labels', 'app', multi: true);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/create_dark.png'));
    final triage = await create();

    await open(const ProjectTarget('P-ORB-001'));
    expect(chip('pod', 'Orbit'), findsOneWidget);
    expect(chip('project', 'P-ORB-001 Engine'), findsOneWidget);
    await title('Minimal');
    final minimal = await create();

    await open(const MilestoneTarget('P-ORB-001', 'M0'));
    expect(find.text('M0 Foundations'), findsWidgets);
    await title('In M0');
    final inM0 = await create() as CreateIssue;
    expect((inM0.pod, inM0.project), ('ORB', 'P-ORB-001'));
    expect(inM0.fields, {'milestone': 'M0'});

    // From a view of the whole workspace: no pod, which is a choice like any other (first in the pod picker).
    await open(const WorkspaceIssuesTarget());
    expect(chip('pod', 'No pod'), findsOneWidget);
    expect(chip('project', 'No project'), findsOneWidget);
    await title('Buy a domain');
    final inNoPod = await create() as CreateIssue;
    expect((inNoPod.pod, inNoPod.project), (noPodKey, null));
    expect(inNoPod.fields, isEmpty);

    // A pod's Projects starts in the pod, with no project; choosing "No pod" there takes the issue out of it.
    await open(const PodProjectsTarget('HAR'));
    expect(chip('pod', 'Harbor'), findsOneWidget);
    expect(chip('project', 'No project'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('create-pod')));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('picker'));
    expect(find.descendant(of: picker, matching: find.text('Any pod')), findsNothing);
    await tester.tap(find.descendant(of: picker, matching: find.text('No pod')));
    await tester.pumpAndSettle();
    expect(chip('pod', 'No pod'), findsOneWidget);
    await title('File the taxes');
    final chosenNoPod = await create() as CreateIssue;
    expect((chosenNoPod.pod, chosenNoPod.project), (noPodKey, null));

    await tester.runAsync(() async {
      final base = filesOf(ws);
      for (final (golden, edit) in [
        ('create-in-triage', triage),
        ('create-minimal-uses-template-defaults', minimal),
        ('create-in-no-pod', inNoPod),
      ]) {
        final dir = temp(copyFixture);
        final j = jsonDecode(File('$goldens/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
        final c = WorkspaceRepository(supportDir: support())
          ..clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        expect(await c.apply(edit), isA<Applied>(), reason: golden);
        expect(filesOf(dir), {...base, ...filesOf('$goldens/$golden/after')}, reason: golden);
        await c.stopBackgroundWork();
      }
    });
    await stopRepository(tester, rec);
  });

  testWidgets('with "No pod" the issue is the workspace\'s own: Issues/NOPOD-001.md, in Triage, and selected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = temp(copyFixture);
    final c = WorkspaceRepository(supportDir: support());
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
    });
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> createNamed(String title) async {
      final field = find.descendant(
        of: find.byKey(const ValueKey('create-title')),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field, title);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      for (var k = 0; k < 240 && !c.workspace!.issues.values.any((i) => i.title == title); k++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    // Home is a view of the whole workspace: C starts with no pod, and creating needs none.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(const ValueKey('create-pod')), matching: find.text('No pod')),
      findsOneWidget,
    );
    await createNamed('Buy a domain');
    expect(find.byKey(const ValueKey('create')), findsNothing, reason: 'created, so the dialog closed');
    expect(find.textContaining('Choose a pod'), findsNothing);
    final made = c.workspace!.issue('NOPOD-001');
    expect(made, isNotNull);
    expect((made!.podKey, made.projectId, made.title, made.status), (noPodKey, null, 'Buy a domain', 'Triage'));
    expect(made.path, 'Issues/NOPOD-001.md');
    expect(File('$ws/Issues/NOPOD-001.md').readAsStringSync(), contains('# NOPOD-001 Buy a domain'));
    expect(nav.selection.current, 'NOPOD-001');
    expect(c.notice.value?.text, 'Created NOPOD-001 Buy a domain');

    // It is in the workspace's Issues, under "Workspace"; the next one from there is NOPOD-002.
    nav.go(const WorkspaceIssuesTarget());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('row-NOPOD-001')), findsOneWidget);
    expect(find.byKey(const ValueKey('group-place:NOPOD')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pumpAndSettle();
    await createNamed('File the taxes');
    expect(File('$ws/Issues/NOPOD-002.md').existsSync(), isTrue);
    expect(find.byKey(const ValueKey('row-NOPOD-002')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  test('the app and a tickify new at the same moment get different IDs', () async {
    if (!File(cli).existsSync()) return markTestSkipped('build the CLI first (tool/build-cli)');
    final dir = temp(copyFixture);
    final c = WorkspaceRepository(supportDir: support())..lintDelay = const Duration(hours: 1);
    await c.open(dir);
    final ids = <String>{};
    for (var round = 0; round < 5; round++) {
      final proc = Process.run(cli, [
        'new',
        'From the CLI $round',
        '--project',
        'P-ORB-001',
        '--workspace',
        dir,
        '--as',
        'Tyler',
        '--json',
      ]);
      final app = c.apply(CreateIssue('ORB', 'From the app $round', project: 'P-ORB-001'));
      final (r, p) = (await app, await proc);
      expect(p.exitCode, 0, reason: '${p.stdout}${p.stderr}');
      final cliId = ((jsonDecode(p.stdout as String) as Map)['data'] as Map)['id'] as String;
      final appId = (r as Applied).plan.changes.whereType<Create>().single.path.split('/').last.split(' ').first;
      expect(cliId, isNot(appId));
      ids.addAll([cliId, appId]);
    }
    expect(ids, hasLength(10));
    final files = Directory('$dir/Pods/ORB/Projects/P-ORB-001/Issues')
        .listSync()
        .map((f) => f.path.split('/').last.split(' ').first);
    expect(files.toSet().length, files.length, reason: 'no two files share an ID');
    await c.stopBackgroundWork();
  });
}
