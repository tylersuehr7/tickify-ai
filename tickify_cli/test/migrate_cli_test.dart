import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/run.dart';

/// `tickify migrate`: a format 1 workspace converted to format 2, on a copy of the fixture.
void main() {
  late String ws;
  setUp(() => ws = fixtureCopy('vault-v1'));
  tearDown(() {
    for (final d in [ws, '$ws-v2']) {
      if (Directory(d).existsSync()) Directory(d).deleteSync(recursive: true);
    }
  });

  /// Every file under [root] by path, trash stamps left out (they carry the time of the run).
  Map<String, String> tree(String root) => {
    for (final f in Directory(root).listSync(recursive: true).whereType<File>())
      f.path.substring(Directory(root).path.length + 1).replaceFirst(RegExp(r'^\.trash/[\d-]+ \d+ '), '.trash/'): f
          .readAsStringSync(),
  };
  final v2 = tree('${Directory.current.path}/../fixtures/vault-v2');

  test('by default the converted workspace is a copy beside it, and the original is untouched', () async {
    final before = tree(ws);
    final r = await tickify(['migrate', '--json'], cwd: ws);
    expect(r.exit, 0, reason: r.out + r.err);
    final data = (jsonDecode(r.out) as Map<String, Object?>)['data']! as Map<String, Object?>;
    expect(data['workspace'], '$ws-v2');
    expect(data['report'], contains('ORB-018 was in Triage/: its status is now Triage (was Backlog)'));
    expect(tree(ws), before);
    expect(tree('$ws-v2'), v2);
    // No folder of the old layout is left behind.
    expect(Directory('$ws-v2/Orbit').existsSync(), isFalse);
    expect(Directory('$ws-v2/Harbor').existsSync(), isFalse);
  });

  test('--dry-run changes nothing; --in-place converts the workspace itself; a second run is refused', () async {
    final before = tree(ws);
    var r = await tickify(['migrate', '--dry-run'], cwd: ws);
    expect(r.exit, 0, reason: r.out + r.err);
    expect(r.out, startsWith('Would convert to format 2'));
    expect(tree(ws), before);
    expect(Directory('$ws-v2').existsSync(), isFalse);
    r = await tickify(['migrate', '--in-place'], cwd: ws);
    expect(r.exit, 0, reason: r.out + r.err);
    expect(tree(ws), v2);
    r = await tickify(['migrate', '--in-place', '--json'], cwd: ws);
    expect(r.exit, 3);
    expect(r.out, contains('NOT_CONVERTIBLE'));
    r = await tickify(['migrate', '--in-place', '--to', 'x'], cwd: ws);
    expect(r.exit, 1);
  });
}
