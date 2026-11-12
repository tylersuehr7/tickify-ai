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

final goldens = '${Directory.current.path}/../../packages/tickify_core/test/goldens';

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

  Future<(Recorder, Nav)> pumpShell(WidgetTester tester, String ws, NavTarget at) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = Recorder(support());
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav()..go(at);
    nav.memory.pageTabs['milestone:P-ORB-001:M0'] = 'Issues';
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() => tester.runAsync(() async => rec.search?.close()));
    return (rec, nav);
  }

  Future<void> submit(WidgetTester tester, Key field, String text) async {
    final f = find.descendant(of: find.byKey(field), matching: find.byType(EditableText));
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('title edit, criterion toggle, add criterion and the Log composer make the M2 goldens', (tester) async {
    final ws = temp(copyFixture);
    final (rec, nav) = await pumpShell(tester, ws, const IssueTarget('ORB-007'));
    final recorded = <String, Edit>{};
    Future<void> record(String golden, Future<void> Function() act) async {
      rec.edits.clear();
      await act();
      expect(rec.edits, hasLength(1), reason: golden);
      recorded[golden] = rec.edits.single;
    }

    await record('edits/criterion-toggle', () async {
      await tester.tap(find.byKey(const ValueKey('criterion-0')));
      await tester.pumpAndSettle();
    });
    await record(
      'edits/criterion-add',
      () => submit(tester, const ValueKey('add-criterion'), 'Every lint fix has a golden.'),
    );
    await record(
      'edits/log-lead-bare',
      () => submit(tester, const ValueKey('log-composer'), 'looked at the lint table.'),
    );
    nav.go(const IssueTarget('ORB-003'));
    await tester.pumpAndSettle();
    await record('moves/rename-rewrites-links', () async {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      await submit(tester, const ValueKey('title-editor-ORB-003'), 'Parse YAML frontmatter');
    });
    await tester.runAsync(() async {
      final base = filesOf(ws);
      for (final MapEntry(key: golden, value: edit) in recorded.entries) {
        final dir = temp(copyFixture);
        final j = jsonDecode(File('$goldens/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
        final c = WorkspaceRepository(supportDir: support())
          ..clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        final r = await c.apply(edit);
        expect(r, isA<Applied>(), reason: golden);
        final expected = {...base, ...filesOf('$goldens/$golden/after')};
        for (final m in (r as Applied).plan.changes.whereType<Move>()) {
          expected.remove(m.from);
        }
        expect(filesOf(dir), expected, reason: golden);
        await c.search?.close();
      }
    });
  });

  test('a rename keeps every link resolving, and undo restores the old name and links', () async {
    final dir = temp(copyFixture);
    final c = WorkspaceRepository(supportDir: support())..lintDelay = const Duration(hours: 1);
    await c.open(dir);
    final before = filesOf(dir);
    expect(await c.apply(const SetTitle('ORB-003', 'Parse YAML frontmatter')), isA<Applied>());
    expect(lint(c.workspace!, now: DateTime.now()).where((p) => p.code.startsWith('link-')), isEmpty);
    expect(c.workspace!.issue('ORB-003')!.path, endsWith('ORB-003 Parse YAML frontmatter.md'));
    expect(await c.undo(), isA<Applied>());
    expect(filesOf(dir), before);
    await c.search?.close();
  });

  testWidgets('E from a list opens the issue with its title in edit; Esc cancels; a click on the title edits', (
    tester,
  ) async {
    final ws = temp(copyFixture);
    final (rec, nav) = await pumpShell(tester, ws, const MilestoneTarget('P-ORB-001', 'M0'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pumpAndSettle();
    expect(nav.current, const IssueTarget('ORB-008'));
    expect(find.byKey(const ValueKey('title-editor-ORB-008')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX); // typed into the field, not a shortcut
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('title-editor-ORB-008')), findsNothing);
    expect(rec.edits, isEmpty);
    expect(nav.current, const IssueTarget('ORB-008')); // Esc cancelled the edit, it didn't go back
    await tester.tap(find.byKey(const ValueKey('title')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('title-editor-ORB-008')), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/title_edit_dark.png'));
  });
}
