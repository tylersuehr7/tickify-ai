import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/data/workspace_watcher.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

const lintId = 'ORB-007';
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
      ..lintDelay = const Duration(hours: 1); // keep background lint out of the way
  });
  tearDown(() async {
    await c.stopBackgroundWork();
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  /// Every file in the workspace (the lock file and dot folders aside), by relative path.
  Map<String, String> files() => {
    for (final f in Directory(ws).listSync(recursive: true).whereType<File>())
      if (!f.path.substring(ws.length).split('/').any((s) => s.startsWith('.')))
        f.path.substring(ws.length + 1): f.readAsStringSync(),
  };

  /// What another process (an agent running tickify) would do.
  Future<void> agentDoes(Edit edit) async {
    final fs = LocalFs(c.root!);
    final now = await loadWorkspace(fs);
    final r = await apply(fs, now, edit, const Agent('claude', 's1'), clock: fixed);
    expect(r, isA<Applied>());
  }

  test('apply writes the file and updates the snapshot at once; the watcher\'s echo changes nothing', () async {
    await c.open(ws);
    final watcher = WorkspaceWatcher(c)..start();
    addTearDown(watcher.stop);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final echoes = <int>[];
    final sub = watcher.applied.stream.listen(echoes.add);
    addTearDown(sub.cancel);
    var notified = 0;
    c.addListener(() => notified++);
    final r = await c.apply(const SetProperty(lintId, 'status', 'In Progress'));
    expect(r, isA<Applied>());
    expect(c.workspace!.issue(lintId)!.status, 'In Progress'); // before any watcher batch
    expect(File('$ws/${c.workspace!.issue(lintId)!.path}').readAsStringSync(), contains('status: In Progress'));
    expect(c.notice.value!.text, 'status of ORB-007 → In Progress');
    final before = notified;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(echoes.every((n) => n == 0), isTrue, reason: '$echoes');
    expect(notified, before);
  });

  test('undo and redo restore the exact bytes for every edit kind; a Batch is one step', () async {
    await c.open(ws);
    final original = files();
    for (final edit in <Edit>[
      const SetProperty(lintId, 'status', 'In Progress'),
      const SetProperty(lintId, 'priority', 1),
      const SetProperty(lintId, 'milestone', 'M1'),
      const SetProperty(lintId, 'parent', 'ORB-010'),
      const AddToList(lintId, 'labels', 'docs'),
      const RemoveFromList(lintId, 'blocked_by', 'ORB-003'),
      const AddToList(lintId, 'waiting_on', 'Sam'),
      const SetTitle(lintId, 'Lint rules'),
      const ToggleCriterion(lintId, 0, true),
      const AddCriterion(lintId, 'docs updated'),
      const AppendLog(lintId, 'tests green'),
      const CreateIssue('ORB', 'Fresh', project: 'P-ORB-001', fields: {'milestone': 'M1'}),
      const MoveIssue(lintId),
      const Batch([SetProperty(lintId, 'priority', 2), SetProperty('ORB-008', 'priority', 2)]),
    ]) {
      expect(await c.apply(edit), isA<Applied>(), reason: '$edit');
      final after = files();
      expect(after, isNot(original), reason: '$edit changed nothing');
      expect(await c.undo(), isA<Applied>(), reason: '$edit undo');
      expect(files(), original, reason: '$edit undo bytes');
      expect(await c.redo(), isA<Applied>(), reason: '$edit redo');
      expect(files(), after, reason: '$edit redo bytes');
      expect(await c.undo(), isA<Applied>());
      expect(c.canUndo, isFalse, reason: '$edit: one step');
    }
  });

  test('undo merges an agent\'s change to another key, and refuses when the same key changed', () async {
    await c.open(ws);
    final path = c.workspace!.issue(lintId)!.path;
    final status = c.workspace!.issue(lintId)!.status;
    await c.apply(const SetProperty(lintId, 'status', 'In Progress'));
    await agentDoes(const AppendLog(lintId, 'agent was here'));
    expect(await c.undo(), isA<Applied>()); // no watcher running: undo reads the disk itself
    var n = parseNote(path, File('$ws/$path').readAsStringSync());
    expect((n.string('status'), n.log.last.text), (status, 'agent was here'));

    await c.apply(const SetProperty(lintId, 'status', 'In Progress'));
    await agentDoes(const SetProperty(lintId, 'status', 'Canceled'));
    final r = await c.undo();
    expect(r, isA<Rejected>());
    expect(c.notice.value!.text, "can't undo: status changed since (now Canceled)");
    expect(c.notice.value!.error, isTrue);
    expect(c.canUndo, isTrue); // still there, for after the agent is done
    n = parseNote(path, File('$ws/$path').readAsStringSync());
    expect(n.string('status'), 'Canceled');
  });

  test('a read-only folder refuses edits and writes nothing', () async {
    File('$ws/README.md').deleteSync();
    await c.open(ws);
    final before = files();
    final r = await c.apply(const SetProperty(lintId, 'status', 'In Progress'));
    expect((r as Rejected).problem.code, 'not-writable');
    expect(files(), before);
  });

  testWidgets('Cmd+Z undoes, Cmd+Shift+Z redoes; the toast shows the notice, then goes', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The real undo is file IO (tested above); here only the keys and the toast, without IO in the fake-time zone.
    final rec = _Recording(support.path);
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav()..go(const IssueTarget(lintId));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> chord(List<LogicalKeyboardKey> mods, LogicalKeyboardKey k) async {
      for (final m in mods) {
        await tester.sendKeyDownEvent(m);
      }
      await tester.sendKeyEvent(k);
      for (final m in mods.reversed) {
        await tester.sendKeyUpEvent(m);
      }
      await tester.pump();
    }

    await chord([LogicalKeyboardKey.metaLeft], LogicalKeyboardKey.keyZ);
    await chord([LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.keyZ);
    expect(rec.calls, ['undo', 'redo']);
    expect(find.text('Redid: x'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const ValueKey('notice')), findsNothing);
    await stopRepository(tester, rec);
  });
}

class _Recording extends WorkspaceRepository {
  _Recording(String support) : super(supportDir: support);
  final calls = <String>[];

  @override
  Future<ApplyResult?> undo() async {
    calls.add('undo');
    notice.value = const Notice('Undid: x');
    return null;
  }

  @override
  Future<ApplyResult?> redo() async {
    calls.add('redo');
    notice.value = const Notice('Redid: x');
    return null;
  }
}
