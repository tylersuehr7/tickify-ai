import 'dart:io';

import 'package:test/test.dart';

import 'support/run.dart';

String snapshot(String root) => [
  for (final f in Directory(
    root,
  ).listSync(recursive: true).whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path)))
    if (!f.path.contains('/.tickify')) '${f.path.substring(root.length)}\n${f.readAsStringSync()}',
].join('\n');

void main() {
  test('lint --fix clears every fixable problem and exits 0', () async {
    for (final c in [
      'claim-stale/fail',
      'header-line-mismatch/fail',
      'filename-mismatch/fail',
      'yaml-unquoted-link/fail',
    ]) {
      final ws = lintFixtureCopy(c);
      addTearDown(() => Directory(ws).deleteSync(recursive: true));
      expect((await tickify(['lint'], cwd: ws)).exit, 3, reason: c);
      final r = await tickify(['lint', '--fix', '--json', '--as', 'Tyler'], cwd: ws);
      expect(r.exit, 0, reason: '$c: ${r.out}');
      final data = envelope(r)['data']! as Map;
      expect(data['problems'], isEmpty, reason: c);
      expect(data['fixed'], isNotEmpty, reason: c);
      expect((await tickify(['lint'], cwd: ws)).out.trim(), 'no problems', reason: c);
    }
  });

  test('with unfixable problems left, lint --fix exits 3', () async {
    final ws = lintFixtureCopy('status-unknown/fail');
    addTearDown(() => Directory(ws).deleteSync(recursive: true));
    final r = await tickify(['lint', '--fix', '--json'], cwd: ws);
    expect(r.exit, 3);
    final problems = ((envelope(r)['data']! as Map)['problems']! as List).cast<Map<String, Object?>>();
    expect(problems.map((p) => (p['code'], p['fixable'])), [('status-unknown', false)]);
  });

  test('lint --fix --dry-run shows the diff and writes nothing', () async {
    final ws = lintFixtureCopy('claim-stale/fail');
    addTearDown(() => Directory(ws).deleteSync(recursive: true));
    final before = snapshot(ws);
    final r = await tickify(['lint', '--fix', '--dry-run'], cwd: ws);
    expect(r.out, contains('-claimed_by: claude/s1'));
    expect(r.out, contains('+++ b/Lint/Projects/P-LNT-001 Main/Issues/LNT-002 First.md'));
    expect(r.exit, 3); // nothing was fixed
    expect(snapshot(ws), before);
  });

  test('a clean workspace lints with exit 0', () async {
    final ws = lintFixtureCopy('_base');
    addTearDown(() => Directory(ws).deleteSync(recursive: true));
    final r = await tickify(['lint'], cwd: ws);
    expect((r.exit, r.out.trim()), (0, 'no problems'));
  });
}
