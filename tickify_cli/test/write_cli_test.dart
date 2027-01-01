import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/run.dart';

void main() {
  late String ws;
  late Set<String> lintBefore;
  setUp(() async {
    ws = fixtureCopy();
    lintBefore = {for (final p in lint(await loadWorkspace(LocalFs(ws)), now: testClock.now())) '$p'};
  });
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  Map<String, Object?> data(Run r) => (envelope(r)['data'] as Map<String, Object?>?) ?? {};
  Map<String, Object?> error(Run r) => envelope(r)['error']! as Map<String, Object?>;
  Future<Workspace> load() => loadWorkspace(LocalFs(ws));
  Future<Set<String>> lintNow() async => {for (final p in lint(await load(), now: testClock.now())) '$p'};
  Future<Set<String>> lintProblems() async => (await lintNow()).difference(lintBefore);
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
    expect(data(r), {'id': 'ORB-021', 'path': 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-021.md'});
    final i = (await load()).issue('ORB-021')!;
    expect('${(i.milestone, i.priority, i.labels, i.note.log.single.session)}', '(M1, 2, [core], tai-m3-1)');
    final t = await tickify(['new', 'Idea: sync', '--triage', '--pod', 'ORB', '--json'], cwd: ws);
    expect(data(t)['path'], 'Pods/ORB/Issues/ORB-022.md');
    final dry = await tickify(['new', 'Not written', '--triage', '--pod', 'ORB', '--dry-run'], cwd: ws);
    expect(dry.out, contains('+++ b/Pods/ORB/Issues/ORB-023.md'));
    expect((await load()).issue('ORB-023'), isNull);
    expect((await tickify(['new', 'x', '--project', 'P-ORB-001', '--triage', '--json'], cwd: ws)).exit, 1);
  });

  test('new with neither --project nor --pod is in no pod; move changes its pod and its ID', () async {
    final n = await tickify(['new', 'Renew the certificate', '--blocked-by', 'ORB-011', '--json'], cwd: ws);
    expect(n.exit, 0, reason: n.out);
    expect(data(n), {'id': 'NOPOD-001', 'path': 'Issues/NOPOD-001.md'});
    final own = (await load()).issue('NOPOD-001')!;
    expect((own.podKey, own.status, own.blockedBy.length), (noPodKey, 'Triage', 1));
    expect((await tickify(['list', '--pod', noPodKey, '--json'], cwd: ws)).out, contains('NOPOD-001'));

    // To a pod: its next ID. The old one still finds it.
    final m = await tickify(['move', 'NOPOD-001', '--pod', 'HAR', '--json'], cwd: ws);
    expect(m.exit, 0, reason: m.out);
    expect(data(m), {
      'id': 'HAR-011',
      'was': 'NOPOD-001',
      'from': 'Issues/NOPOD-001.md',
      'to': 'Pods/HAR/Issues/HAR-011.md',
    });
    // An agent that knew it by the old ID still reaches it: every issue command takes one.
    expect(data(await tickify(['show', 'NOPOD-001', '--json'], cwd: ws))['id'], 'HAR-011');
    expect(data(await tickify(['log', 'NOPOD-001', 'still here.', '--json'], cwd: ws))['id'], 'HAR-011');
    expect(data(await tickify(['set', 'NOPOD-001', 'priority', '2', '--json'], cwd: ws))['id'], 'HAR-011');
    // It blocks an issue of another pod, which `show` reports from either side.
    expect(data(await tickify(['show', 'ORB-011', '--json'], cwd: ws))['blocks'], contains('HAR-011'));
    // To a project of another pod, then out of every pod.
    final p = await tickify(['move', 'HAR-011', '--project', 'P-ORB-001', '--json'], cwd: ws);
    expect((data(p)['id'], data(p)['to']), ('ORB-021', 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-021.md'));
    final out = await tickify(['move', 'ORB-021', '--no-pod'], cwd: ws);
    expect(out.out, contains('ORB-021 → NOPOD-002'));
    expect((await load()).issue('NOPOD-002')!.note.list('aliases'), ['NOPOD-001', 'HAR-011', 'ORB-021']);
    expect(await lintProblems(), isEmpty);
    // One place at a time.
    expect((await tickify(['move', 'NOPOD-002', '--pod', 'ORB', '--no-pod', '--json'], cwd: ws)).exit, 1);
    expect((await tickify(['move', 'NOPOD-002', '--json'], cwd: ws)).exit, 1);
    expect(error(await tickify(['move', 'ORB-010', '--pod', 'HAR', '--json'], cwd: ws))['code'], 'EPIC_HAS_ISSUES');
  });

  test('new --triage is still accepted (it is what leaving --project out does) and is not in the help', () async {
    final r = await tickify(['new', 'From an old script', '--pod', 'ORB', '--triage', '--json'], cwd: ws);
    expect(data(r)['path'], 'Pods/ORB/Issues/ORB-021.md');
    expect((await tickify(['new', 'Nope', '--project', 'P-ORB-001', '--triage', '--json'], cwd: ws)).exit, 1);
    // Help is printed, not written to the command's output.
    Future<String> help(String command) async {
      final lines = <String>[];
      await runZoned(
        () => tickify([command, '--help']),
        zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)),
      );
      return lines.join('\n');
    }

    expect(await help('new'), contains('--project'));
    expect(await help('new'), isNot(contains('--triage')));
    // Moving out of a project is still `move --triage`: that one does something.
    expect(await help('move'), contains('--triage'));
  });

  test('set title: one scoped load is enough, and gives what a full load gives', () async {
    final scoped = await tickify(['set', 'ORB-003', 'title', 'Parse YAML', '--json', '--dry-run'], cwd: ws);
    final whole = await tickify(
      ['set', 'ORB-003', 'title', 'Parse YAML', '--json', '--dry-run'],
      cwd: ws,
      env: {'TICKIFY_FULL_LOAD': '1'},
    );
    expect(scoped.exit, 0, reason: scoped.out);
    expect(scoped.out, whole.out);
    // By an old ID too (HAR-009 was ORB-020).
    final old = await tickify(['set', 'ORB-020', 'title', 'Renamed', '--json'], cwd: ws);
    expect(data(old)['id'], 'HAR-009');
    expect((await load()).issue('HAR-009')!.title, 'Renamed');
  });

  test('new --pod alone makes an issue in no project; next --pod finds the pod\'s first ready issue', () async {
    final t = await tickify(['new', 'Idea: sync', '--pod', 'ORB', '--json'], cwd: ws);
    expect(data(t)['path'], 'Pods/ORB/Issues/ORB-021.md');
    expect((await load()).issue('ORB-021')!.status, 'Triage');
    expect((await tickify(['new', 'x', '--pod', 'ORB', '--project', 'P-ORB-001', '--triage'], cwd: ws)).exit, 1);
    // The pod's own ready issues come before any project's (the new one is in Triage: not ready).
    expect(data(await tickify(['next', '--pod', 'ORB', '--json'], cwd: ws))['id'], 'ORB-019');
    // Without one, the first ready issue of its projects, in ID order.
    await tickify(['set', 'ORB-019', 'status', 'Backlog', '--as', 'Tyler'], cwd: ws);
    final expected = nextIssue(await load(), (await load()).project('P-ORB-001')!, now: testClock.now());
    expect(data(await tickify(['next', '--pod', 'ORB', '--json'], cwd: ws))['id'], expected!.id);
    await tickify(['set', 'ORB-021', 'status', 'Todo', '--as', 'Tyler'], cwd: ws);
    final own = await tickify(['next', '--pod', 'ORB', '--claim', '--json'], cwd: ws, env: agent);
    expect((data(own)['id'], data(own)['claimed_by']), ('ORB-021', 'claude/tai-m3-1'));
    expect((await tickify(['next', '--json'], cwd: ws)).exit, 1); // neither --project nor --pod
    expect((error(await tickify(['next', '--pod', 'NOPE', '--json'], cwd: ws))['code']), 'NOT_FOUND');
  });

  test('section: writes a section, adds an optional one in its place, removes it when emptied', () async {
    const path = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md';
    String file() => File('$ws/$path').readAsStringSync();
    final r = await tickify(
      ['section', 'ORB-008', 'Findings', 'Two parsers disagree.\n\n- yaml\n- ours', '--json'],
      cwd: ws,
      env: agent,
    );
    expect(r.exit, 0, reason: r.out);
    expect(data(r), {'id': 'ORB-008', 'section': 'Findings', 'present': true});
    expect(file(), contains('## Findings\nTwo parsers disagree.\n\n- yaml\n- ours\n'));
    expect(file().indexOf('## Findings'), lessThan(file().indexOf('## Log')));
    // From a file.
    final text = File('$ws/../findings-${ws.split('/').last}.md')..writeAsStringSync('From a file.\n');
    addTearDown(text.deleteSync);
    await tickify(['section', 'ORB-008', 'Findings', '--file', text.path], cwd: ws, env: agent);
    expect(file(), contains('## Findings\nFrom a file.\n'));
    // Emptied: the optional section goes.
    final gone = await tickify(['section', 'ORB-008', 'Findings', '', '--json'], cwd: ws, env: agent);
    expect(data(gone)['present'], isFalse);
    expect(file(), isNot(contains('## Findings')));
    // The Log and criteria have their own commands.
    final log = await tickify(['section', 'ORB-008', 'Log', 'x', '--json'], cwd: ws);
    expect((log.exit, error(log)['code']), (3, 'NOT_EDITABLE'));
    expect((await tickify(['section', 'ORB-008', 'Findings'], cwd: ws)).exit, 1);
  });

  test('guide prints the guide; --write makes AGENTS.md and keeps what its owner wrote', () async {
    final printed = await tickify(['guide']);
    expect(printed.out.trim(), agentGuideBlock());
    final f = File('$ws/AGENTS.md')..writeAsStringSync('# Ours\n\nBe kind.\n');
    final dry = await tickify(['guide', '--write', '--dry-run'], cwd: ws);
    expect(dry.out, contains('+# Working in this workspace'));
    expect(f.readAsStringSync(), '# Ours\n\nBe kind.\n');
    final w = await tickify(['guide', '--write', '--json'], cwd: ws);
    expect(data(w), {'path': 'AGENTS.md', 'version': agentGuideVersion, 'changed': true});
    expect(f.readAsStringSync(), '${agentGuideBlock()}\n\n# Ours\n\nBe kind.\n');
    expect(data(await tickify(['guide', '--write', '--json'], cwd: ws))['changed'], isFalse);
    // A workspace without one: lint says so, and its fix writes it.
    f.deleteSync();
    final lint = await tickify(['lint', '--json'], cwd: ws);
    expect([for (final p in data(lint)['problems']! as List) (p as Map)['code']], contains('agent-guide-missing'));
    await tickify(['lint', '--fix'], cwd: ws);
    expect(f.readAsStringSync(), withAgentGuide(null));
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
    expect(w.issue('HAR-009')!.parent, '[[HAR-006]]');
    expect((w.issue('ORB-008')!.note['estimate'], w.issue('ORB-008')!.parent), (0.5, null));
    final rn = await tickify(['set', 'ORB-003', 'title', 'Parse YAML', '--json', '--as', 'Tyler'], cwd: ws);
    expect(rn.exit, 0);
    expect((await load()).issue('ORB-003')!.path, 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-003.md');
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
    expect(data(m)['to'], 'Pods/ORB/Projects/P-ORB-002/Issues/ORB-008.md');
    expect(data(await tickify(['move', 'ORB-008', '--triage', '--json'], cwd: ws))['to'], 'Pods/ORB/Issues/ORB-008.md');
    final l = await tickify(['log', 'ORB-007', 'tests first; 3 of 5 green.', '--json'], cwd: ws, env: agent);
    expect(data(l)['line'], '- 2026-11-12 10:00 (agent, session tai-m3-1): tests first; 3 of 5 green.');
    expect(
      data(await tickify(['log', 'ORB-007', 'reviewed.', '--json', '--as', 'Sam'], cwd: ws))['line'],
      '- 2026-11-12 10:00 (Human): reviewed.', // a person is Human, whoever it is (F-24),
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
