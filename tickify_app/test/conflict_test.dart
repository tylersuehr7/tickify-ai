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

import 'support/fixture.dart';
import 'support/pump.dart';

final fixed = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

void main() {
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path)
      ..clock = fixed
      ..lintDelay = const Duration(hours: 1);
  });
  tearDown(() async {
    await c.stopBackgroundWork();
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  /// Opens, then an agent changes ORB-007's status (and priority) on disk while the app's snapshot is still old.
  Future<String> conflictOnStatus() async {
    await c.open(ws);
    final fs = LocalFs(ws);
    for (final e in [const SetProperty('ORB-007', 'status', 'Canceled'), const SetProperty('ORB-007', 'priority', 1)]) {
      expect(await apply(fs, await loadWorkspace(fs), e, const Agent('claude', 's1'), clock: fixed), isA<Applied>());
    }
    final r = await c.apply(const SetProperty('ORB-007', 'status', 'In Progress'));
    expect(r, isA<Conflict>());
    final pending = c.conflict.value!;
    expect(
      (pending.conflict.key, pending.conflict.mine, pending.conflict.theirs),
      ('status', 'In Progress', 'Canceled'),
    );
    return '$ws/${c.workspace!.issue('ORB-007')!.path}';
  }

  test('a same-key conflict writes nothing; Keep mine re-applies mine and keeps their other change', () async {
    final path = await conflictOnStatus();
    expect(File(path).readAsStringSync(), contains('status: Canceled'));
    expect(await c.resolveConflict(keepMine: true), isA<Applied>());
    final n = parseNote(path, File(path).readAsStringSync());
    expect((n.string('status'), n.integer('priority')), ('In Progress', 1));
    expect(c.workspace!.issue('ORB-007')!.status, 'In Progress');
    expect(c.conflict.value, isNull);
    expect(c.canUndo, isTrue);
  });

  test('Keep theirs leaves the file byte for byte as the other writer left it', () async {
    final path = await conflictOnStatus();
    final theirs = File(path).readAsStringSync();
    expect(await c.resolveConflict(keepMine: false), isNull);
    expect(File(path).readAsStringSync(), theirs);
    expect(c.workspace!.issue('ORB-007')!.status, 'Canceled'); // the snapshot caught up
    expect(c.notice.value!.text, 'Kept theirs: status is Canceled');
    expect(c.canUndo, isFalse);
  });

  testWidgets('the dialog shows both values; 1, Esc, arrows + Enter and clicks choose', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = _Recording(support.path);
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav()..go(const IssueTarget('ORB-007'));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    final path = rec.workspace!.issue('ORB-007')!.path;
    Future<void> raise() async {
      rec.conflict.value = PendingConflict(
        Conflict(path, 'status', 'In Progress', 'Canceled'),
        const SetProperty('ORB-007', 'status', 'In Progress'),
      );
      await tester.pumpAndSettle();
    }

    await raise();
    expect(find.text('status changed while you were editing it'), findsOneWidget);
    expect(find.text('In Progress'), findsWidgets);
    expect(
      find.descendant(of: find.byKey(const ValueKey('conflict-theirs')), matching: find.text('Canceled')),
      findsOneWidget,
    );
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/conflict_dark.png'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ); // modal: the list doesn't move
    expect(nav.selection.current, isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pumpAndSettle();
    await raise();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await raise();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await raise();
    await tester.tap(find.byKey(const ValueKey('conflict-mine')));
    await tester.pumpAndSettle();
    expect(rec.choices, [true, false, false, true]);
    expect(find.byKey(const ValueKey('conflict')), findsNothing);
    expect(nav.current, const IssueTarget('ORB-007')); // Esc chose, it didn't go back
    await stopRepository(tester, rec);
  });
}

class _Recording extends WorkspaceRepository {
  _Recording(String support) : super(supportDir: support);
  final choices = <bool>[];

  @override
  Future<ApplyResult?> resolveConflict({required bool keepMine}) async {
    choices.add(keepMine);
    conflict.value = null;
    return null;
  }
}
