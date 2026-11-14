import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';
import 'package:yaml/yaml.dart';

Object? plain(YamlNode n) {
  if (n is YamlMap) return {for (final e in n.nodes.entries) '${(e.key as YamlNode).value}': plain(e.value)};
  if (n is YamlList) return [for (final v in n.nodes) plain(v)];
  return n.value;
}

/// Every frontmatter block under [roots] read by [fastFrontmatter] must equal package:yaml's reading (when the fast
/// path accepts it); returns how many were accepted and how many fell back.
(int, int) compareAll(List<String> roots) {
  var fast = 0, fallback = 0;
  for (final root in roots) {
    final d = Directory(root);
    if (!d.existsSync()) continue;
    for (final f in d.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.md'))) {
      final text = f.readAsStringSync().replaceAll('\r\n', '\n');
      if (!text.startsWith('---\n')) continue;
      final end = text.indexOf('\n---', 4);
      if (end < 0) continue;
      final yaml = text.substring(4, end);
      final got = fastFrontmatter(yaml);
      if (got == null) {
        fallback++;
        continue;
      }
      fast++;
      final YamlNode ref;
      try {
        ref = loadYamlNode(yaml);
      } on YamlException {
        fail('${f.path}: fast path accepted YAML that package:yaml rejects');
      }
      final want = ref is YamlMap ? plain(ref)! as Map : <String, Object?>{};
      expect({for (final e in got.entries) e.key: e.value.value}, want, reason: f.path);
      if (ref is YamlMap) {
        for (final e in ref.nodes.entries) {
          final key = '${(e.key as YamlNode).value}';
          expect(got[key]!.startLine, (e.key as YamlNode).span.start.line + 1, reason: '${f.path} $key start');
        }
      }
    }
  }
  return (fast, fallback);
}

void main() {
  final repo = '${Directory.current.path}/..';
  test('the fast path equals package:yaml on every fixture, golden and generated note', () {
    // A generated workspace (tool/gen_vault.dart), made for the test.
    final generated = Directory.systemTemp.createTempSync('tks_fast_');
    addTearDown(() => generated.deleteSync(recursive: true));
    final gen = Process.runSync(Platform.resolvedExecutable, [
      'run', '$repo/tool/gen_vault.dart', '--issues', '1000', '--seed', '1', '--out', generated.path, //
    ]);
    expect(gen.exitCode, 0, reason: '${gen.stderr}');
    final (fast, fallback) = compareAll(['$repo/fixtures', '$repo/tickify_core/test/goldens', generated.path]);
    // ignore: avoid_print
    print('fast path: $fast accepted, $fallback fell back to package:yaml');
    expect(fast, greaterThan(1000));
  });

  test('scalars resolve like the core schema', () {
    final f = fastFrontmatter(
      'a: 3\nb: 0.25\nc: -2\nd: true\ne: null\nf: ~\ng: 2026-11-04\nh: "q: \\"x\\""\n'
      "i: 'it''s'\nj: ALP-001\nk:\nl: []\nm:\n  - x\n  - \"[[T-1 A]]\"\n",
    )!;
    expect(
      {for (final e in f.entries) e.key: e.value.value},
      {
        'a': 3,
        'b': 0.25,
        'c': -2,
        'd': true,
        'e': null,
        'f': null,
        'g': '2026-11-04',
        'h': 'q: "x"',
        'i': "it's",
        'j': 'ALP-001',
        'k': null,
        'l': <Object?>[],
        'm': ['x', '[[T-1 A]]'],
      },
    );
    expect((f['m']!.startLine, f['m']!.endLine), (13, 15));
  });

  test('anything unusual falls back', () {
    for (final y in [
      'a: [x, y]',
      'a: |\n  text',
      'a:\n  b: 1',
      'a: x # comment',
      'a: &anchor x',
      'a: *ref',
      'a: "x" y',
      'a: {b: 1}',
      'a: 1\na: 2',
      'a: - x',
      'a: "\\u00e9"',
      ' a: 1',
    ]) {
      expect(fastFrontmatter(y), isNull, reason: y);
    }
  });
}
