import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/run.dart';

/// `tickify recur` (format/v1.md F-38), at the tests' fixed time (Thursday 2026-11-12).
void main() {
  late String ws;
  setUp(() {
    ws = fixtureCopy();
    Directory('$ws/Orbit/Templates/Recurring').createSync(recursive: true);
    File('$ws/Orbit/Templates/Recurring/Weekly review.md').writeAsStringSync(
      '---\nrecurs: weekly on Mon\npriority: 2\ncreated: 2026-11-01\n---\n\n# Weekly review\n\n## Acceptance criteria\n\n'
      '- [ ] Triage the inbox\n',
    );
    File('$ws/Orbit/Templates/Recurring/Release.md')
        .writeAsStringSync('---\nrecurs: monthly on the 1st\nstarts: 2026-12-01\n---\n\n# Release\n');
  });
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  const agent = {'TICKIFY_SESSION': 'tai-m9-2', 'TICKIFY_AGENT': 'claude'};

  test('--list shows each schedule and when it is due or next', () async {
    final r = await tickify(['recur', '--list'], cwd: ws);
    expect(r.exit, 0, reason: r.out);
    expect(r.out, contains('ORB  Release  ·  Monthly on the 1st  ·  next 2026-12-01'));
    expect(r.out, contains('ORB  Weekly review  ·  Weekly on Monday  ·  due 2026-11-09'));
  });

  test('makes what is due, once: a second run (or a second machine) finds nothing', () async {
    final dry = await tickify(['recur', '--dry-run', '--json'], cwd: ws, env: agent);
    expect(envelope(dry)['data'], [
      {
        'template': 'Orbit/Templates/Recurring/Weekly review.md',
        'day': '2026-11-09',
        'path': 'Orbit/Triage/ORB-021 Weekly review 2026-11-09.md',
        'dry_run': true,
      },
    ]);
    expect(File('$ws/Orbit/Triage/ORB-021 Weekly review 2026-11-09.md').existsSync(), isFalse);

    final r = await tickify(['recur'], cwd: ws, env: agent);
    expect(r.exit, 0, reason: r.out);
    expect(r.out.trim(), 'ORB-021  Orbit/Triage/ORB-021 Weekly review 2026-11-09.md');
    final i = (await loadWorkspace(LocalFs(ws))).issue('ORB-021')!;
    expect((i.priority, i.note.criteria.single.text, i.note.log.single.session), (2, 'Triage the inbox', 'tai-m9-2'));
    expect(
      File('$ws/Orbit/Templates/Recurring/Weekly review.md').readAsStringSync(),
      contains('last_created: 2026-11-09'),
    );

    expect((await tickify(['recur'], cwd: ws)).out.trim(), 'nothing due');
  });
}
