// TDP TD-2: tickify_core is pure Dart. No Flutter, dart:ui, dart:ffi or dart:mirrors under lib/,
// and no dependency outside the allowlist. Proven on every `tool/check` run.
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
}
