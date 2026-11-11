import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/state/controller.dart';
import 'package:tickify_app/state/nav.dart';
import 'package:tickify_app/views/main_views.dart';
import 'package:tickify_app/views/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'controller_test.dart' show copyFixture;
import 'picker_test.dart' show Recorder, filesOf;

final goldens = '${Directory.current.path}/../../packages/tickify_core/test/goldens/creates';
final cli = '${Directory.current.path}/../../build/tickify';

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

  testWidgets('C opens the create dialog with the view\'s defaults; the files match the M2 create goldens', (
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
        home: Shell(controller: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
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

    await open(const TriageTarget('ORB'));
    await title('Idea: offline sync');
    await pick('priority', 'Low');
    await pick('labels', 'app', multi: true);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/create_dark.png'));
    final triage = await create();

    await open(const ProjectTarget('P-ORB-001'));
    await title('Minimal');
    final minimal = await create();

    await open(const MilestoneTarget('P-ORB-001', 'M0'));
    expect(find.text('M0 Foundations'), findsWidgets);
    await title('In M0');
    final inM0 = await create() as CreateIssue;
    expect((inM0.team, inM0.project), ('ORB', 'P-ORB-001'));
    expect(inM0.fields, {'milestone': 'M0'});

    await tester.runAsync(() async {
      final base = filesOf(ws);
      for (final (golden, edit) in [('create-in-triage', triage), ('create-minimal-uses-template-defaults', minimal)]) {
        final dir = temp(copyFixture);
        final j = jsonDecode(File('$goldens/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
        final c = WorkspaceController(supportDir: support())
          ..clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        expect(await c.apply(edit), isA<Applied>(), reason: golden);
        expect(filesOf(dir), {...base, ...filesOf('$goldens/$golden/after')}, reason: golden);
        await c.search?.close();
      }
      await rec.search?.close();
    });
  });

  test('the app and a tickify new at the same moment get different IDs', () async {
    if (!File(cli).existsSync()) markTestSkipped('build the CLI first (tool/build-cli)');
    final dir = temp(copyFixture);
    final c = WorkspaceController(supportDir: support())..lintDelay = const Duration(hours: 1);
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
    final files = Directory('$dir/Orbit/Projects/P-ORB-001 Engine/Issues')
        .listSync()
        .map((f) => f.path.split('/').last.split(' ').first);
    expect(files.toSet().length, files.length, reason: 'no two files share an ID');
    await c.search?.close();
  });
}
