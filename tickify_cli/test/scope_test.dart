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

  test('list and next: scoped equals full for every project, team and milestone', () async {
    for (final p in full.projects.values) {
      await same(['list', '--project', p.id]);
      await same(['next', '--project', p.id]);
      for (final m in p.milestones.keys) {
        await same(['list', '--project', p.id, '--milestone', m]);
        await same(['next', '--project', p.id, '--milestone', m]);
        await same(['list', '--project', p.id, '--milestone', m, '--ready']);
      }
    }
    for (final t in full.teams.keys) {
      await same(['list', '--team', t]);
      await same(['list', '--team', t, '--ready']);
    }
  });
}
