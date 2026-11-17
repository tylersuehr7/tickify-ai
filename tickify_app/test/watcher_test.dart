import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/data/workspace_watcher.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

void main() {
  late String ws, support;
  late WorkspaceRepository c;
  late WorkspaceWatcher w;
  setUp(() async {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
    c = WorkspaceRepository(supportDir: support);
    await c.open(ws);
    w = WorkspaceWatcher(c)..start(reconcileEvery: null);
    await Future<void>.delayed(const Duration(milliseconds: 300)); // let FSEvents settle
  });
  tearDown(() async {
    await w.stop();
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  /// Writes, then waits for the snapshot to show [check]; returns the delay in ms.
  Future<double> change(void Function() write, bool Function() check) async {
    final sw = Stopwatch()..start();
    final done = Completer<void>();
    void listener() {
      if (check() && !done.isCompleted) done.complete();
    }

    c.addListener(listener);
    write();
    await done.future.timeout(const Duration(seconds: 5));
    c.removeListener(listener);
    return sw.elapsedMicroseconds / 1000;
  }

  test('an external edit, a new file and a deletion show up; the selection is kept', () async {
    final nav = Nav()..selection.select('ORB-007');
    final lint = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    final ms = await change(
      () => lint.writeAsStringSync(lint.readAsStringSync().replaceFirst('status: Todo', 'status: In Progress')),
      () => c.workspace!.issue('ORB-007')!.status == 'In Progress',
    );
    expect(nav.selection.current, 'ORB-007');
    final newIssue = File('$ws/Orbit/Triage/ORB-099 Watched.md');
    final ms2 = await change(
      () => newIssue.writeAsStringSync(
        lint.readAsStringSync().replaceAll('ORB-007', 'ORB-099').replaceAll('Lint', 'Watched'),
      ),
      () => c.workspace!.issue('ORB-099') != null,
    );
    final ms3 = await change(() => newIssue.deleteSync(), () => c.workspace!.issue('ORB-099') == null);
    // ignore: avoid_print
    print(
      'watcher (debug build): edit ${ms.toStringAsFixed(0)} ms, create ${ms2.toStringAsFixed(0)} ms, delete ${ms3.toStringAsFixed(0)} ms',
    );
    expect(ms, lessThan(1000));
  });

  test(
    'boards: opened with their text, an outside edit shows up, a new milestone\'s view is in the snapshot',
    () async {
      const path = 'Orbit/Projects/P-ORB-001 Engine/Board.base';
      final board = File('$ws/$path');
      expect(c.workspace!.boards[path], board.readAsStringSync());
      await change(
        () => board.writeAsStringSync('${board.readAsStringSync()}  - type: table\n    name: Mine\n'),
        () => c.workspace!.boards[path]?.contains('name: Mine') ?? false,
      );
      await c.apply(const CreateMilestone('P-ORB-001', 'Telemetry'));
      expect(board.readAsStringSync(), contains('    name: M2\n'));
      expect(c.workspace!.boards[path], board.readAsStringSync());
    },
  );

  test('an atomic save (temp file renamed over the target, as tickify and Obsidian do) shows up', () async {
    final lint = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    final tmp = File('${lint.parent.path}/.tickify-tmp-ORB-007 Lint.md.1-0');
    final ms = await change(() {
      tmp.writeAsStringSync(lint.readAsStringSync().replaceFirst('status: Todo', 'status: In Review'));
      tmp.renameSync(lint.path);
    }, () => c.workspace!.issue('ORB-007')!.status == 'In Review');
    // ignore: avoid_print
    print('watcher (debug build): atomic save ${ms.toStringAsFixed(0)} ms');
  });

  test('rewriting a file with the same content changes nothing (our own writes are ignored)', () async {
    var notified = 0;
    c.addListener(() => notified++);
    final lint = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    final changedCounts = <int>[];
    final sub = w.applied.stream.listen(changedCounts.add);
    lint.writeAsStringSync(lint.readAsStringSync());
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await sub.cancel();
    expect(notified, 0);
    expect(changedCounts.every((n) => n == 0), isTrue);
  });

  test('reconcile catches a change made while not watching', () async {
    await w.stop();
    w = WorkspaceWatcher(c); // not started: no events
    w.start(reconcileEvery: null);
    await w.stop();
    final w2 = WorkspaceWatcher(c);
    w2.start(reconcileEvery: null);
    await w2.stop(); // stats recorded, no watching
    final lint = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    lint.writeAsStringSync(lint.readAsStringSync().replaceFirst('priority: 3', 'priority: 1'));
    expect(w2.reconcile(), 1);
    expect(c.workspace!.issue('ORB-007')!.priority, 1);
    w = WorkspaceWatcher(c)..start(reconcileEvery: null);
  });

  test('a burst of more than 200 changes reloads everything', () async {
    final reloads = <int>[];
    final sub = w.applied.stream.listen(reloads.add);
    for (var k = 0; k < 250; k++) {
      File('$ws/Orbit/_Library/bulk-$k.md').writeAsStringSync('# $k\n');
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    await sub.cancel();
    expect(c.workspace!.notes.keys.where((k) => k.contains('bulk-')).length, 250);
  });
}
