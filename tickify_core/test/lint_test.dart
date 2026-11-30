import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final now = DateTime.parse('2026-11-10T12:00:00-05:00');
final fixtures = '${Directory.current.path}/../fixtures';

Map<String, String> readTree(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return {};
  return {
    for (final f in dir.listSync(recursive: true).whereType<File>())
      f.path.substring(root.length + 1): f.readAsStringSync(),
  };
}

/// `_base` with an overlay applied: files replace or add; `_delete.txt` lists paths to remove.
Map<String, String> overlay(String dir) {
  final files = readTree('$fixtures/lint/_base');
  final over = readTree(dir);
  for (final p in (over.remove('_delete.txt') ?? '').split('\n').where((l) => l.isNotEmpty)) {
    files.remove(p);
  }
  return {...files, ...over};
}

/// `path:line code` (1-based line) or `path code`.
String format(Problem p) => '${p.path}${p.line == null ? '' : ':${p.line! + 1}'} ${p.code}';

void main() {
  test('the base workspace has the current guide for agents (UPDATE_GOLDENS=1 rewrites it)', () {
    final f = File('$fixtures/lint/_base/$agentGuidePath');
    if (Platform.environment['UPDATE_GOLDENS'] == '1') f.writeAsStringSync(withAgentGuide(null));
    expect(f.readAsStringSync(), withAgentGuide(null));
  });

  test('the base workspace lints clean', () {
    expect(lint(buildWorkspace(overlay('/nonexistent')), now: now).map(format), isEmpty);
  });

  final cases = Directory(
    '$fixtures/lint',
  ).listSync().whereType<Directory>().map((d) => d.path.split('/').last).where((n) => n != '_base').toList()..sort();

  test('every case has pass, fail and expected', () {
    expect(cases.length, greaterThanOrEqualTo(28));
    for (final c in cases) {
      for (final part in ['pass', 'fail', 'expected.txt']) {
        expect(
          FileSystemEntity.typeSync('$fixtures/lint/$c/$part'),
          isNot(FileSystemEntityType.notFound),
          reason: '$c/$part',
        );
      }
    }
  });

  for (final c in cases) {
    group(c, () {
      test('pass lints clean', () {
        expect(lint(buildWorkspace(overlay('$fixtures/lint/$c/pass')), now: now).map(format), isEmpty);
      });
      test('fail reports exactly expected.txt (code and line)', () {
        final actual = lint(buildWorkspace(overlay('$fixtures/lint/$c/fail')), now: now).map(format).toList();
        final expected = File('$fixtures/lint/$c/expected.txt').readAsLinesSync().where((l) => l.isNotEmpty).toList();
        // `* code` matches any path and line (side effects of the main problem).
        final exact = expected.where((e) => !e.startsWith('* ')).toList()..sort();
        final loose = expected.where((e) => e.startsWith('* ')).map((e) => e.substring(2)).toList()..sort();
        final actualExact = actual.where((a) => !loose.contains(a.split(' ').last)).toList()..sort();
        final actualLoose = actual.map((a) => a.split(' ').last).where(loose.contains).toSet().toList()..sort();
        expect(actualExact, exact, reason: 'all problems: $actual');
        expect(actualLoose, loose, reason: 'all problems: $actual');
        expect(actual.any((a) => a.endsWith(' $c')), isTrue, reason: 'the rule itself must fire');
      });
    });
  }

  test('vault-v2 lints with exactly the two documented stale claims', () async {
    final ws = await loadWorkspace(LocalFs('$fixtures/vault-v2'));
    expect(lint(ws, now: now).map(format), [
      'Pods/HAR/Projects/P-HAR-001/Issues/HAR-004.md:15 claim-stale',
      'Pods/ORB/Projects/P-ORB-001/Issues/ORB-011.md:14 claim-stale',
    ]);
  });
}
