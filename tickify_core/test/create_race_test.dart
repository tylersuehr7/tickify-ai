import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

void main() {
  test('a create whose ID another writer takes between plan and write retries with the next ID', () async {
    final local = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final files = {for (final e in await local.list()) e.path: (await local.read(e.path))!};
    final fs = MemoryFs(files);
    const theirs = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-021.md';
    var once = true;
    fs.beforeWrite = (path) {
      if (once) {
        once = false;
        fs.put(theirs, files['Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md']!.replaceAll('ORB-007', 'ORB-021'));
      }
    };
    final r = await apply(
      fs,
      buildWorkspace(files),
      const CreateIssue('ORB', 'Mine', project: 'P-ORB-001'),
      const Human('Tyler'),
      clock: clock,
    );
    expect(r, isA<Applied>());
    expect(
      (r as Applied).plan.changes.whereType<Create>().single.path,
      'Pods/ORB/Projects/P-ORB-001/Issues/ORB-022.md',
    );
    expect(await fs.read(theirs), isNotNull);
  });

  test('a move to another pod whose new ID another writer takes between plan and write gets the next ID', () async {
    final local = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final files = {for (final e in await local.list()) e.path: (await local.read(e.path))!};
    final fs = MemoryFs(files);
    // The other writer's issue is in one of the pod's projects; the move goes to the pod's own Issues folder, so
    // the two files never share a path: only the ID is the same.
    const theirs = 'Pods/HAR/Projects/P-HAR-001/Issues/HAR-011.md';
    final theirText = files['Pods/HAR/Projects/P-HAR-001/Issues/HAR-007.md']!.replaceAll('HAR-007', 'HAR-011');
    var once = true;
    fs.beforeWrite = (path) {
      if (once) {
        once = false;
        fs.put(theirs, theirText);
      }
    };
    final ws = buildWorkspace(files);
    final planned = (plan(ws, const MoveIssue('ORB-008', toPod: 'HAR'), const Human('Tyler'), clock) as Planned).plan;
    final move = planned.changes.whereType<Move>().single;
    expect((move.path, move.unique), ('Pods/HAR/Issues/HAR-011.md', 'HAR-011.'));
    expect(move.within, ['Pods/HAR/Issues', 'Pods/HAR/Projects/P-HAR-001/Issues']);
    // Undoing it reserves nothing: the old ID is the issue's own.
    expect(planned.inverse.changes.whereType<Move>().single.unique, isNull);

    final r = await apply(fs, ws, const MoveIssue('ORB-008', toPod: 'HAR'), const Human('Tyler'), clock: clock);
    expect(r, isA<Applied>());
    expect((r as Applied).plan.changes.whereType<Move>().single.path, 'Pods/HAR/Issues/HAR-012.md');
    final now = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    expect(now[theirs], theirText);
    expect(now.keys.where((k) => k.endsWith('/HAR-011.md')), [theirs]);
    expect(now.keys.where((k) => k.endsWith('/ORB-008.md')), isEmpty);
    final after = buildWorkspace(now);
    final moved = after.issue('HAR-012')!;
    expect(moved.path, 'Pods/HAR/Issues/HAR-012.md');
    expect(moved.aliases, ['ORB-008']);
    expect(after.index.resolveIssue('ORB-008')?.id, 'HAR-012');
    // Nothing the first attempt wrote is left: no link follows the ID it did not get.
    for (final MapEntry(key: path, value: text) in now.entries) {
      if (path == theirs || path == 'AGENTS.md') continue; // the guide's example is HAR-011
      expect(text, isNot(contains('HAR-011')), reason: path);
      if (path != moved.path) expect(text, isNot(contains('[[ORB-008')), reason: path);
    }
  });

  test('on disk, a move does not take an ID that a file in the pod already has', () async {
    final dir = Directory.systemTemp.createTempSync('tickify-move-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final fs = LocalFs(dir.path);
    await fs.writeAtomic('Pods/ORB/Issues/ORB-018.md', 'mine\n');
    await fs.writeAtomic('Pods/HAR/Projects/P-HAR-001/Issues/HAR-011.md', 'theirs\n');
    const within = ['Pods/HAR/Issues', 'Pods/HAR/Projects/P-HAR-001/Issues'];
    await expectLater(
      fs.move('Pods/ORB/Issues/ORB-018.md', 'Pods/HAR/Issues/HAR-011.md', unique: 'HAR-011.', within: within),
      throwsStateError,
    );
    expect(await fs.read('Pods/ORB/Issues/ORB-018.md'), 'mine\n');
    await fs.move('Pods/ORB/Issues/ORB-018.md', 'Pods/HAR/Issues/HAR-012.md', unique: 'HAR-012.', within: within);
    expect(await fs.read('Pods/HAR/Issues/HAR-012.md'), 'mine\n');
  });
}
