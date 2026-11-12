import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/run.dart';

void main() {
  late String ws;
  setUp(() => ws = fixtureCopy());
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  Map<String, Object?> data(Run r) => (envelope(r)['data'] as Map<String, Object?>?) ?? {};
  Map<String, Object?> error(Run r) => envelope(r)['error']! as Map<String, Object?>;
  Future<Workspace> load() => loadWorkspace(LocalFs(ws));
  const agent = {'TICKIFY_SESSION': 'tai-m3-1', 'TICKIFY_AGENT': 'claude'};

  test('new in a project, in Triage, and --dry-run', () async {
    final r = await tickify(
      [
        'new',
        'Undo stack',
        '--project',
        'P-ORB-001',
        '--milestone',
        'M1',
        '--parent',
        'ORB-010',
        '--label',
        'core',
        '--blocked-by',
        'ORB-011',
        '--priority',
        '2',
        '--json',
      ],
      cwd: ws,
      env: agent,
    );
    expect(r.exit, 0, reason: r.out);
    expect(data(r), {'id': 'ORB-021', 'path': 'Orbit/Projects/P-ORB-001 Engine/Issues/ORB-021 Undo stack.md'});
    final i = (await load()).issue('ORB-021')!;
    expect('${(i.milestone, i.priority, i.labels, i.note.log.single.session)}', '(M1, 2, [core], tai-m3-1)');
    final t = await tickify(['new', 'Idea: sync', '--triage', '--team', 'ORB', '--json'], cwd: ws);
    expect(data(t)['path'], 'Orbit/Triage/ORB-022 Idea- sync.md');
    final dry = await tickify(['new', 'Not written', '--triage', '--team', 'ORB', '--dry-run'], cwd: ws);
    expect(dry.out, contains('+++ b/Orbit/Triage/ORB-023 Not written.md'));
    expect((await load()).issue('ORB-023'), isNull);
    expect((await tickify(['new', 'x', '--json'], cwd: ws)).exit, 1); // neither --project nor --triage
  });

  test('set: scalars, lists, parent by ID, title renames, null clears', () async {
    for (final args in [
      ['ORB-007', 'status', 'In Progress'],
      ['ORB-007', 'priority', '1'],
      ['ORB-007', 'labels', '+docs'],
      ['ORB-007', 'labels', '-core'],
      ['ORB-008', 'blocked_by', '+ORB-007'],
      ['HAR-009', 'parent', 'HAR-006'],
      ['ORB-008', 'estimate', '0.5'],
      ['ORB-008', 'parent', 'null'],
    ]) {
      final r = await tickify(['set', ...args, '--json', '--as', 'Tyler'], cwd: ws);
      expect(r.exit, 0, reason: '$args ${r.out}');
    }
    final w = await load();
    final i = w.issue('ORB-007')!;
    expect('${(i.status, i.priority, i.labels, i.note.headerLine!.priority)}', '(In Progress, 1, [docs], Urgent)');
    expect(w.index.blockers(w.issue('ORB-008')!).map((b) => b.id), ['ORB-007']);
    expect(w.issue('HAR-009')!.parent, '[[HAR-006 Queue]]');
    expect((w.issue('ORB-008')!.note['estimate'], w.issue('ORB-008')!.parent), (0.5, null));
    final rn = await tickify(['set', 'ORB-003', 'title', 'Parse YAML', '--json', '--as', 'Tyler'], cwd: ws);
    expect(rn.exit, 0);
    expect((await load()).issue('ORB-003')!.path, 'Orbit/Projects/P-ORB-001 Engine/Issues/ORB-003 Parse YAML.md');
    final bad = await tickify(['set', 'ORB-007', 'labels', '+ux', '--json'], cwd: ws);
    expect((bad.exit, error(bad)['code']), (3, 'LABEL_UNKNOWN'));
    expect((await tickify(['set', 'ORB-007', 'labels', 'core', '--json'], cwd: ws)).exit, 1); // list needs +/-
    expect((await tickify(['set', 'ORB-999', 'status', 'Todo', '--json'], cwd: ws)).exit, 2);
  });

  test('rules: an agent cannot set Done or In Review with open criteria; --as Tyler can', () async {
    final done = await tickify(['set', 'ORB-003', 'status', 'Done', '--json'], cwd: ws, env: agent);
    expect((done.exit, error(done)['code']), (3, 'RULE_FORBIDDEN_STATUS'));
    final review = await tickify(['set', 'ORB-007', 'status', 'In Review', '--json'], cwd: ws, env: agent);
    expect((review.exit, error(review)['code']), (3, 'RULE_CRITERIA_OPEN'));
    expect((await tickify(['set', 'ORB-003', 'status', 'Done', '--as', 'Tyler'], cwd: ws)).exit, 0);
    expect((await tickify(['set', 'ORB-007', 'status', 'In Review', '--as', 'Tyler'], cwd: ws)).exit, 0);
  });

  test('move, log, check, add-criterion', () async {
    final m = await tickify([
      'move',
      'ORB-008',
      '--project',
      'P-ORB-002',
      '--milestone',
      'M1',
      '--parent',
      'ORB-014',
      '--json',
    ], cwd: ws);
    expect(data(m)['to'], 'Orbit/Projects/P-ORB-002 Docs/Issues/ORB-008 Docs pass.md');
    expect(
      data(await tickify(['move', 'ORB-008', '--triage', '--json'], cwd: ws))['to'],
      'Orbit/Triage/ORB-008 Docs pass.md',
    );
    final l = await tickify(['log', 'ORB-007', 'tests first; 3 of 5 green.', '--json'], cwd: ws, env: agent);
    expect(data(l)['line'], '- 2026-11-12 (agent, session tai-m3-1): tests first; 3 of 5 green.');
    expect(
      data(await tickify(['log', 'ORB-007', 'reviewed.', '--json', '--as', 'Sam'], cwd: ws))['line'],
      '- 2026-11-12 (Sam): reviewed.',
    );
    expect(data(await tickify(['check', 'ORB-015', '2', '--json'], cwd: ws)), {
      'id': 'ORB-015',
      'n': 2,
      'checked': true,
    });
    expect(data(await tickify(['check', 'ORB-015', 'Install', '--uncheck', '--json'], cwd: ws))['n'], 1);
    expect((await tickify(['check', 'ORB-015', 'Nope', '--json'], cwd: ws)).exit, 2);
    expect(data(await tickify(['add-criterion', 'ORB-007', 'Fix goldens.', '--json'], cwd: ws))['n'], 2);
    final c = (await load()).issue('ORB-015')!.note.criteria;
    expect(c.map((x) => x.checked), [false, true]);
  });

  test('claim, release, claimed by another live session, next and next --claim', () async {
    final now = '2026-11-12T10:00:00-05:00';
    final cl = await tickify(['claim', 'ORB-007', '--json'], cwd: ws, env: agent);
    expect(data(cl), {'id': 'ORB-007', 'claimed_by': 'claude/tai-m3-1', 'claimed_at': now});
    final other = await tickify(['claim', 'ORB-007', '--json', '--session', 'someone-else'], cwd: ws);
    expect((other.exit, error(other)['code']), (3, 'RULE_CLAIMED'));
    expect(data(await tickify(['release', 'ORB-007', '--json'], cwd: ws, env: agent))['claimed_by'], isNull);
    final n = await tickify(['next', '--project', 'P-HAR-001', '--milestone', 'M2', '--json'], cwd: ws);
    expect(data(n)['id'], 'HAR-007');
    final nc = await tickify(
      ['next', '--project', 'P-HAR-001', '--milestone', 'M2', '--claim', '--json'],
      cwd: ws,
      env: agent,
    );
    expect((data(nc)['id'], data(nc)['claimed_by']), ('HAR-007', 'claude/tai-m3-1'));
    final again = await tickify([
      'next',
      '--project',
      'P-HAR-001',
      '--milestone',
      'M2',
      '--claim',
      '--json',
      '--session',
      'b',
    ], cwd: ws);
    expect(data(again)['id'], 'HAR-008'); // HAR-007 is claimed now
    expect(data(await tickify(['next', '--project', 'P-ORB-002', '--json'], cwd: ws)), isEmpty);
  });

  group('two processes running next --claim at once', () {
    late String exe;
    setUpAll(() async {
      exe = '${Directory.systemTemp.createTempSync('tks_exe_').path}/tickify';
      final r = await Process.run(Platform.resolvedExecutable, ['compile', 'exe', 'bin/tickify.dart', '-o', exe]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });

    test('never hand the same issue to both (20 rounds)', () async {
      for (var round = 0; round < 20; round++) {
        final copy = fixtureCopy();
        final runs = await Future.wait([
          for (final s in ['a', 'b'])
            Process.run(exe, [
              'next',
              '--project',
              'P-HAR-001',
              '--milestone',
              'M2',
              '--claim',
              '--json',
              '--session',
              '$s$round',
            ], workingDirectory: copy),
        ]);
        final ids = [for (final r in runs) ((jsonDecode(r.stdout as String) as Map)['data']! as Map)['id']];
        expect(ids.toSet().length, 2, reason: 'round $round: $ids ${runs.map((r) => r.stderr)}');
        expect(ids.toSet(), {'HAR-007', 'HAR-008'});
        Directory(copy).deleteSync(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
