import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/run.dart';

void main() {
  late String ws;
  late Workspace full;
  setUpAll(() async {
    ws = fixtureCopy();
    full = await loadWorkspace(LocalFs(ws));
  });
  tearDownAll(() => Directory(ws).deleteSync(recursive: true));

  Future<void> same(List<String> args) async {
    final scoped = await tickify([...args, '--json'], cwd: ws);
    final whole = await tickify([...args, '--json'], cwd: ws, env: {'TICKIFY_FULL_LOAD': '1'});
    expect((scoped.exit, scoped.out), (whole.exit, whole.out), reason: args.join(' '));
  }

  test('show: scoped equals full for every issue', () async {
    for (final id in full.issues.keys) {
      await same(['show', id]);
    }
  });

  test('list and next: scoped equals full for every project, pod and milestone', () async {
    for (final p in full.projects.values) {
      await same(['list', '--project', p.id]);
      await same(['next', '--project', p.id]);
      for (final m in p.milestones.keys) {
        await same(['list', '--project', p.id, '--milestone', m]);
        await same(['next', '--project', p.id, '--milestone', m]);
        await same(['list', '--project', p.id, '--milestone', m, '--ready']);
      }
    }
    for (final t in full.pods.keys) {
      await same(['list', '--pod', t]);
      await same(['list', '--pod', t, '--ready']);
    }
  });

  test('an old ID written by hand: scoped equals full for what reads blockers and parents', () async {
    // ORB-020 is what HAR-009 was before it moved to Harbor (F-12): only HAR-009's `aliases` says so.
    final own = fixtureCopy();
    addTearDown(() => Directory(own).deleteSync(recursive: true));
    void edit(String path, String from, String to) {
      final f = File('$own/$path');
      final text = f.readAsStringSync();
      expect(text, contains(from), reason: path);
      f.writeAsStringSync(text.replaceFirst(from, to));
    }

    edit('Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md', 'blocked_by: []', 'blocked_by:\n  - "[[ORB-020]]"');
    edit('Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md', 'status: Backlog', 'status: Todo');
    edit('Pods/HAR/Projects/P-HAR-001/Issues/HAR-009.md', 'status: Backlog', 'status: Done');
    Future<void> sameHere(List<String> args) async {
      final scoped = await tickify([...args, '--json', '--as', 'Tyler'], cwd: own);
      final whole = await tickify([...args, '--json', '--as', 'Tyler'], cwd: own, env: {'TICKIFY_FULL_LOAD': '1'});
      expect((scoped.exit, scoped.out), (whole.exit, whole.out), reason: args.join(' '));
      expect(scoped.exit, 0, reason: '${args.join(' ')}: ${scoped.out}');
    }

    // Its blocker is resolved, so it is ready: a load that cannot follow the old ID says it is not.
    final ready = await tickify(['list', '--project', 'P-ORB-001', '--ready', '--json'], cwd: own);
    expect(ready.out, contains('"ORB-008"'));
    await sameHere(['list', '--project', 'P-ORB-001', '--ready']);
    await sameHere(['list', '--pod', 'ORB', '--ready']);
    await sameHere(['show', 'ORB-008']);
    // Commands given the old ID, as the issue and as what it names.
    await sameHere(['show', 'ORB-020']);
    await sameHere(['set', 'ORB-020', 'priority', '2', '--dry-run']);
    await sameHere(['set', 'ORB-007', 'blocked_by', '+ORB-020', '--dry-run']);
    await sameHere(['set', 'ORB-008', 'blocked_by', '-ORB-020', '--dry-run']);
    await sameHere(['set', 'ORB-007', 'parent', 'null', '--dry-run']);
    final added = await tickify(['set', 'ORB-007', 'blocked_by', '+ORB-020', '--json', '--as', 'Tyler'], cwd: own);
    expect(added.exit, 0, reason: added.out);
    expect(
      File('$own/Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md').readAsStringSync(),
      contains('  - "[[HAR-009]]"'),
    );
  });
}
