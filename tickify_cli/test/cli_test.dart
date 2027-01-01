import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_cli/src/cli.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/run.dart';

void main() {
  late String ws;
  setUp(() => ws = fixtureCopy());
  tearDown(() => Directory(ws).deleteSync(recursive: true));

  group('workspace discovery (TAI-035)', () {
    test('--workspace', () async {
      final r = await tickify(['info', '--json', '--workspace', ws]);
      expect((r.exit, (envelope(r)['data']! as Map)['root']), (0, ws));
    });
    test('TICKIFY_WORKSPACE', () async {
      final r = await tickify(['info', '--json'], env: {'TICKIFY_WORKSPACE': ws});
      expect((envelope(r)['data']! as Map)['root'], ws);
    });
    test('walks up from a nested folder', () async {
      final r = await tickify(['info', '--json'], cwd: '$ws/Pods/ORB/Projects/P-ORB-001/Issues');
      expect((envelope(r)['data']! as Map)['root'], ws);
    });
    test('not found: exit 5, NO_WORKSPACE', () async {
      final empty = Directory.systemTemp.createTempSync('tks_none_');
      addTearDown(() => empty.deleteSync());
      final r = await tickify(['info', '--json'], cwd: empty.path);
      expect(r.exit, 5);
      expect((envelope(r)['error']! as Map)['code'], 'NO_WORKSPACE');
      final text = await tickify(['info'], cwd: empty.path);
      expect(text.err, startsWith('tickify: NO_WORKSPACE: '));
    });
  });

  group('actor (TD-15)', () {
    test('agent by default, with session from flag, env, or generated', () {
      expect('${resolveActor(null, 's1', {}, testClock)}', '${const Agent('agent', 's1')}');
      final a =
          resolveActor(null, null, {'TICKIFY_SESSION': 'tai-m3-1', 'TICKIFY_AGENT': 'claude'}, testClock) as Agent;
      expect((a.name, a.session), ('claude', 'tai-m3-1'));
      final g = resolveActor(null, null, {}, testClock) as Agent;
      expect(g.session, 'cli-20261112-1000');
    });
    test('--as is a human', () {
      expect((resolveActor('Tyler', 's1', {}, testClock) as Human).member, 'Tyler');
    });
    test('info reports it', () async {
      final r = await tickify(['info', '--json', '--workspace', ws, '--session', 'x9']);
      expect((envelope(r)['data']! as Map)['actor'], {'kind': 'agent', 'name': 'agent', 'session': 'x9'});
    });
  });

  group('envelope and exit codes (TD-16)', () {
    test('success envelope', () async {
      final r = await tickify(['version', '--json']);
      expect(r.exit, 0);
      expect(envelope(r), {
        'v': 1,
        'ok': true,
        'data': {'cli': cliVersion, 'format': 2},
      });
      expect((await tickify(['version'])).out.trim(), 'tickify $cliVersion (format 2)');
    });
    test('version names the commit a build was made from (tool/build-cli records it)', () {
      expect(versionLine(commit: ''), 'tickify $cliVersion (format 2)');
      expect(versionLine(commit: 'c127138+dirty'), 'tickify $cliVersion c127138+dirty (format 2)');
      expect(versionData(commit: 'c127138'), {'cli': cliVersion, 'commit': 'c127138', 'format': 2});
      expect(versionData(commit: ''), {'cli': cliVersion, 'format': 2});
    });
    test('usage error: exit 1', () async {
      final r = await tickify(['frobnicate', '--json']);
      expect((r.exit, (envelope(r)['error']! as Map)['code']), (1, 'USAGE'));
      expect((await tickify(['version', '--bogus'])).exit, 1);
    });
    test('core problems map to exit 2, 3 and 4', () {
      CliError e(String code) => CliError.fromProblem(Problem(code, 'm', path: 'p.md'));
      expect(
        [
          for (final c in ['not-found', 'rule-forbidden-status', 'rule-criteria-open', 'label-unknown', 'contention'])
            (e(c).code, e(c).exit),
        ],
        [
          ('NOT_FOUND', 2),
          ('RULE_FORBIDDEN_STATUS', 3),
          ('RULE_CRITERIA_OPEN', 3),
          ('LABEL_UNKNOWN', 3),
          ('CONTENTION', 4),
        ],
      );
    });
  });
}
