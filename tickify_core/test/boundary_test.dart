// TDP TD-2: tickify_core is pure Dart. No Flutter, dart:ui, dart:ffi or dart:mirrors under lib/,
// and no dependency outside the allowlist. Proven on every `tool/check` run.
//
// Also here: how long a file may be, for this package and for tickify_cli (which has no long file, and so no test
// of its own for it). tickify_app/test/boundary_test.dart has the app's.
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

const allowedDependencies = {'collection', 'crypto', 'meta', 'path', 'yaml'};
const forbiddenImports = ['package:flutter', 'dart:ui', 'dart:ffi', 'dart:mirrors'];
final _directive = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);

/// Problems for the package at [root]; empty when it respects the boundary.
List<String> boundaryProblems(String root) {
  final problems = <String>[];
  final pubspec = loadYaml(File('$root/pubspec.yaml').readAsStringSync()) as YamlMap;
  final deps = (pubspec['dependencies'] as YamlMap?)?.keys.cast<String>() ?? const <String>[];
  for (final d in deps) {
    if (!allowedDependencies.contains(d)) {
      problems.add('pubspec.yaml: dependency "$d" is outside the TD-2 allowlist');
    }
  }
  final lib = Directory('$root/lib');
  for (final f in lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    final rel = f.path.substring(root.length + 1);
    for (final m in _directive.allMatches(f.readAsStringSync())) {
      final uri = m[1]!;
      if (forbiddenImports.any(uri.startsWith)) problems.add('$rel: imports $uri');
      if (uri.startsWith('package:')) {
        final pkg = uri.substring(8, uri.indexOf('/'));
        if (pkg != 'tickify_core' && !allowedDependencies.contains(pkg)) {
          problems.add('$rel: imports $uri (not allowed)');
        }
      }
    }
  }
  return problems;
}

/// How long a file under `lib/` may be, in lines.
const lineLimit = 500;

/// The files of tickify_core over [lineLimit] today, with their length. A listed file may not grow; one that is at
/// the limit or under comes off the list. To print the map as it is now (from tickify_core/):
///   find lib -name '*.dart' | xargs wc -l | awk '$1 > 500 && $2 != "total" {printf "  \x27%s\x27: %d,\n", $2, $1}' |
/// sort
const longFiles = <String, int>{
  'lib/src/edit.dart': 2826,
  'lib/src/migrate.dart': 683,
  'lib/src/rules.dart': 502,
  'lib/src/text.dart': 527,
  'lib/src/workspace.dart': 562,
};

/// The files under `lib/` of the package at [root] longer than [limit] lines that [baseline] does not list, the
/// listed ones that grew, and the listed ones that are gone or no longer over it.
List<String> lengthProblems(String root, {int limit = lineLimit, Map<String, int> baseline = const {}}) {
  final problems = <String>[];
  final files = Directory('$root/lib').listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final lengths = {
    for (final f in files.where((f) => f.path.endsWith('.dart')))
      f.path.substring(root.length + 1): '\n'.allMatches(f.readAsStringSync()).length,
  };
  for (final MapEntry(key: path, value: lines) in lengths.entries) {
    final recorded = baseline[path];
    if (recorded == null) {
      if (lines > limit) {
        problems.add('$path is $lines lines, over $limit: split it (`part` files by section, or a file per concern)');
      }
    } else if (lines > recorded) {
      problems.add('$path grew from $recorded to $lines lines: it is over $limit already and may only get shorter');
    } else if (lines <= limit) {
      problems.add('$path is $lines lines, within $limit now: take it out of longFiles');
    }
  }
  for (final path in baseline.keys.where((path) => !lengths.containsKey(path))) {
    problems.add('$path is gone: take it out of longFiles');
  }
  return problems;
}

void main() {
  test('tickify_core respects the TD-2 boundary', () {
    expect(boundaryProblems(Directory.current.path), isEmpty);
  });

  test('the check catches a forbidden import and a forbidden dependency', () {
    final tmp = Directory.systemTemp.createTempSync('tks_boundary_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    File('${tmp.path}/pubspec.yaml').writeAsStringSync('name: x\ndependencies:\n  yaml: any\n  sqlite3: any\n');
    Directory('${tmp.path}/lib').createSync();
    File('${tmp.path}/lib/a.dart').writeAsStringSync("import 'package:flutter/widgets.dart';\nimport 'dart:ffi';\n");
    expect(boundaryProblems(tmp.path), [
      'pubspec.yaml: dependency "sqlite3" is outside the TD-2 allowlist',
      'lib/a.dart: imports package:flutter/widgets.dart',
      'lib/a.dart: imports package:flutter/widgets.dart (not allowed)',
      'lib/a.dart: imports dart:ffi',
    ]);
  });

  test('a file of tickify_core stays within $lineLimit lines, or within its length in longFiles', () {
    expect(lengthProblems(Directory.current.path, baseline: longFiles), isEmpty);
  });

  test('every file of tickify_cli stays within $lineLimit lines', () {
    expect(lengthProblems('${Directory.current.parent.path}/tickify_cli'), isEmpty);
  });

  test('the check catches a new long file, a listed one that grew, one that is short now, and one that is gone', () {
    final tmp = Directory.systemTemp.createTempSync('tks_boundary_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    Directory('${tmp.path}/lib/src').createSync(recursive: true);
    void file(String path, int lines) => File('${tmp.path}/$path').writeAsStringSync('x\n' * lines);
    file('lib/a.dart', 5);
    file('lib/src/new_long.dart', 6);
    file('lib/src/grew.dart', 9);
    file('lib/src/shrank.dart', 7);
    file('lib/src/short_now.dart', 5);
    final problems = lengthProblems(
      tmp.path,
      limit: 5,
      baseline: const {
        'lib/src/grew.dart': 8,
        'lib/src/shrank.dart': 8,
        'lib/src/short_now.dart': 8,
        'lib/src/gone.dart': 8,
      },
    );
    expect(problems, [
      'lib/src/grew.dart grew from 8 to 9 lines: it is over 5 already and may only get shorter',
      startsWith('lib/src/new_long.dart is 6 lines, over 5: split it'),
      'lib/src/short_now.dart is 5 lines, within 5 now: take it out of longFiles',
      'lib/src/gone.dart is gone: take it out of longFiles',
    ]);
  });
}
