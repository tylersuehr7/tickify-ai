// The app's layout rules (AGENTS.md, "App code layout"), checked on every `tool/check` run instead of left to be
// remembered: where OS calls live, what a `*_rules.dart` may import, that rules and view models are tested, which
// folder may import which, and how long a file may be. Each rule is proved on a failing case below, as
// tickify_core/test/boundary_test.dart proves its own.
//
// A table or a baseline here says how the code is today. Changing one is how a change to the architecture is made
// on purpose: the test fails until the table says what the code does.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// ---------------------------------------------------------------------------------------------------------------------
// The tables

/// Where OS calls are made from: a method channel, a process, a file dialog. Each is a function value there, so
/// tests can replace it.
const platformFile = 'lib/data/platform.dart';

/// The files that make an OS call of their own, and why they may. Not a place to add to: put the call in
/// [platformFile] as a hook.
const osCallsElsewhere = <String, String>{
  'lib/main.dart': 'the watch benchmark (TICKIFY_BENCH=watch) runs the real `tickify`, to time a reload end to end',
  'lib/library/document_entries.dart':
      'one `stat` reads the files\' birth times, which dart:io does not expose; it fails soft and is remembered',
};

/// The Flutter libraries a `*_rules.dart` must not import: rules are pure functions, tested without a widget.
/// (`foundation`, `painting` and `services` hold values such as keys and colors, and are fine.)
const widgetLibraries = ['widgets', 'material', 'cupertino', 'rendering'];

/// The rules files with no `test/rules/<name>_test.dart` yet. It may only shrink: write the test, take the line out.
const rulesWithoutTests = <String>{'lib/home/home_rules.dart', 'lib/start/start_rules.dart'};

/// The view models with no `test/view_models/<name>_test.dart` yet. It may only shrink.
const viewModelsWithoutTests = <String>{};

/// Which folder of `lib/` imports which, as it is today (`(lib)` is the files in `lib/` itself). `common/`, `data/`
/// and `easter_eggs/` import no other folder: they know no feature. A new edge fails until it is added here, which is
/// the moment to ask whether it is intended; one that is gone fails until it is taken out.
const folderImports = <String, Set<String>>{
  '(lib)': {'application', 'data', 'home', 'shell'},
  'agents': {'common', 'data', 'shell'},
  'ai': {'common', 'data', 'projects', 'shell'},
  'application': {'common', 'easter_eggs'},
  'common': {},
  'data': {},
  'document_editor': {'common', 'data', 'documents', 'issues', 'mermaid_viewer', 'projects', 'shell'},
  'documents': {'common', 'data', 'document_editor', 'shell'},
  'easter_eggs': {},
  'home': {'common', 'data', 'projects', 'shell'},
  'issues': {'ai', 'common', 'data', 'document_editor', 'mermaid_viewer', 'shell'},
  'library': {'common', 'data', 'documents', 'projects', 'shell'},
  'mermaid_viewer': {'common', 'data', 'shell'},
  'problems': {'common', 'data', 'shell'},
  'projects': {'ai', 'common', 'data', 'document_editor', 'issues', 'library', 'mermaid_viewer', 'shell'},
  'settings': {'application', 'common', 'data', 'documents', 'easter_eggs', 'projects', 'shell'},
  'shell': {
    ...{'agents', 'ai', 'application', 'common', 'data', 'document_editor', 'documents', 'home', 'issues'},
    ...{'library', 'mermaid_viewer', 'problems', 'projects', 'settings', 'start'},
  },
  'start': {'application', 'common', 'data', 'settings', 'shell'},
};

/// The files that read the wall clock (`DateTime.now()`), and why they may. Everything else takes the time from the
/// repository's clock (`repository.clock.now()`, which tests stop) or as a `now` argument: a view that read the
/// wall clock had goldens that failed on New Year's Day.
const wallClockReads = <String, String>{
  'lib/data/workspace_repository.dart': 'a temp file\'s name, which only has to be new',
  'lib/settings/about_section.dart': 'how fast the version was clicked: real seconds, whatever day the workspace says',
};

/// How wide a comment may be (`analysis_options.yaml`'s page width). The formatter wraps code to it, and leaves
/// comments as they were written.
const columnLimit = 120;

/// How long a file under `lib/` may be, in lines (AGENTS.md: split a big one into `part` files by section).
const lineLimit = 500;

/// The files over [lineLimit] today, with their length. A listed file may not grow; one that is at the limit or
/// under comes off the list. To print the map as it is now (from tickify_app/):
///   find lib -name '*.dart' | xargs wc -l | awk '$1 > 500 && $2 != "total" {printf "  \x27%s\x27: %d,\n", $2, $1}' | sort
const longFiles = <String, int>{
  'lib/common/markdown/markdown_view.dart': 622,
  'lib/data/workspace_repository.dart': 511,
  'lib/document_editor/document_editor_view_model.dart': 746,
  'lib/settings/workflow_tables.dart': 562,
  'lib/shell/palette.dart': 542,
  'lib/shell/shell.dart': 520,
  'lib/shell/sidebar_widgets.dart': 800,
};

// ---------------------------------------------------------------------------------------------------------------------
// The checks: each gives the problems of the package at [root], none when the rule holds.

final _directive = RegExp(r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''', multiLine: true);
final _osCall = RegExp(r'\b(?:MethodChannel|EventChannel)\(|\bProcess\.(?:run|runSync|start)\(|package:file_selector/');

/// The Dart files under `lib/` of the package at [root], by their path from it (`lib/shell/nav.dart`), in order.
Map<String, String> libFiles(String root) {
  final lib = Directory('$root/lib');
  final files = lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return {for (final f in files) f.path.substring(root.length + 1): f.readAsStringSync()};
}

/// OS calls outside [platformFile], but for the files in [allowed]; and the files in [allowed] that make none.
List<String> osCallProblems(String root, {Map<String, String> allowed = osCallsElsewhere}) {
  final problems = <String>[];
  final files = libFiles(root);
  for (final MapEntry(key: path, value: text) in files.entries) {
    if (path == platformFile || allowed.containsKey(path)) continue;
    for (final m in _osCall.allMatches(text)) {
      problems.add(
        '$path:${_lineOf(text, m.start)}: "${m[0]}" is an OS call: make it a hook in $platformFile (a function '
        'value, so tests can replace it) and call that',
      );
    }
  }
  for (final path in allowed.keys) {
    if (!_osCall.hasMatch(files[path] ?? '')) {
      problems.add('$path makes no OS call any more: take it out of osCallsElsewhere');
    }
  }
  return problems;
}

/// The `*_rules.dart` files that import a Flutter widget library.
List<String> rulesImportProblems(String root) => [
  for (final MapEntry(key: path, value: text) in libFiles(root).entries)
    if (path.endsWith('_rules.dart'))
      for (final m in _directive.allMatches(text))
        if (widgetLibraries.any((library) => m[1] == 'package:flutter/$library.dart'))
          '$path: imports ${m[1]}: a rules file holds pure functions (tested in test/rules/ without a widget); what '
              'draws or needs a BuildContext goes in the view',
];

/// The rules files and view models with no test file of their name, but for those in the baselines; and the ones in
/// a baseline that have one now.
List<String> untestedProblems(
  String root, {
  Set<String> rules = rulesWithoutTests,
  Set<String> viewModels = viewModelsWithoutTests,
}) {
  final problems = <String>[];
  void check(String suffix, String folder, Set<String> baseline, String baselineName) {
    final found = libFiles(root).keys.where((path) => path.endsWith('$suffix.dart')).toSet();
    for (final path in found) {
      final name = path.substring(path.lastIndexOf('/') + 1, path.length - '.dart'.length);
      final test = 'test/$folder/${name}_test.dart';
      final tested = File('$root/$test').existsSync();
      if (!tested && !baseline.contains(path)) problems.add('$path has no $test: write it');
      if (tested && baseline.contains(path)) problems.add('$path has $test now: take it out of $baselineName');
    }
    for (final path in baseline.difference(found)) {
      problems.add('$path is gone: take it out of $baselineName');
    }
  }

  check('_rules', 'rules', rules, 'rulesWithoutTests');
  check('_view_model', 'view_models', viewModels, 'viewModelsWithoutTests');
  return problems;
}

/// The folder of `lib/` that [path] (from the package's root) is in; `(lib)` for a file in `lib/` itself.
String _folderOf(String path) {
  final parts = path.split('/');
  return parts.length > 2 ? parts[1] : '(lib)';
}

/// The path [uri] names when imported from [from], or null when it is not a file of this package's `lib/`.
String? _imported(String from, String uri) {
  const own = 'package:tickify_app/';
  if (uri.startsWith(own)) return 'lib/${uri.substring(own.length)}';
  if (uri.contains(':')) return null;
  final parts = from.split('/')..removeLast();
  for (final part in uri.split('/')) {
    if (part == '..') {
      parts.removeLast();
    } else if (part != '.') {
      parts.add(part);
    }
  }
  return parts.join('/');
}

/// The folder imports [table] does not have, and the ones it has that no file makes any more.
List<String> folderImportProblems(String root, {Map<String, Set<String>> table = folderImports}) {
  final problems = <String>[];
  final made = <String, Set<String>>{};
  for (final MapEntry(key: path, value: text) in libFiles(root).entries) {
    final from = _folderOf(path);
    made.putIfAbsent(from, () => {});
    for (final m in _directive.allMatches(text)) {
      final target = _imported(path, m[1]!);
      if (target == null) continue;
      final to = _folderOf(target);
      if (to == from) continue;
      made[from]!.add(to);
      if (!(table[from]?.contains(to) ?? false)) {
        problems.add(
          '$path: imports ${m[1]}: $from/ does not import $to/ today. Add \'$to\' to \'$from\' in folderImports if '
          'the dependency is intended; otherwise move the code to where both can reach it',
        );
      }
    }
  }
  for (final MapEntry(key: from, value: allowed) in table.entries) {
    for (final to in allowed.difference(made[from] ?? const {})) {
      problems.add('$from/ no longer imports $to/: take \'$to\' out of \'$from\' in folderImports');
    }
  }
  return problems;
}

/// The files under `lib/` longer than [limit] lines that [baseline] does not list, the listed ones that grew, and
/// the listed ones that are gone or no longer over it.
List<String> lengthProblems(String root, {int limit = lineLimit, Map<String, int> baseline = longFiles}) {
  final problems = <String>[];
  final lengths = {
    for (final MapEntry(key: path, value: text) in libFiles(root).entries) path: '\n'.allMatches(text).length,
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

/// Reads of the wall clock outside the files in [allowed]; and the files in [allowed] that read it no more.
List<String> wallClockProblems(String root, {Map<String, String> allowed = wallClockReads}) {
  final problems = <String>[];
  final files = libFiles(root);
  final read = RegExp(r'\bDateTime\.now\(');
  for (final MapEntry(key: path, value: text) in files.entries) {
    if (allowed.containsKey(path)) continue;
    for (final m in read.allMatches(text)) {
      problems.add(
        '$path:${_lineOf(text, m.start)}: reads the wall clock: take the time from the repository '
        '(`repository.clock.now()`) or as a `now` argument, so a test can stop it',
      );
    }
  }
  for (final path in allowed.keys) {
    if (!read.hasMatch(files[path] ?? '')) {
      problems.add('$path reads no wall clock any more: take it out of wallClockReads');
    }
  }
  return problems;
}

/// The test files under [root] (`test/`, `tool/`) that make a repository and never stop it. Its lint and its search
/// index work in the background: still running when the test deletes its folders, they fail after the test has
/// ended, or the delete does (test/README.md).
List<String> unstoppedRepositoryProblems(String root) {
  final makes = RegExp(r'(?<![A-Za-z])(WorkspaceRepository|Recorder)\(');
  final stops = RegExp(r'stopRepository\(|stopBackgroundWork|Opened\(');
  final files = [
    for (final folder in ['test', 'tool'])
      if (Directory('$root/$folder').existsSync())
        ...Directory('$root/$folder')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')),
  ]..sort((a, b) => a.path.compareTo(b.path));
  return [
    for (final f in files)
      if (!f.path.endsWith('/boundary_test.dart'))
        if (f.readAsStringSync() case final text when makes.hasMatch(text) && !stops.hasMatch(text))
          '${f.path.substring(root.length + 1)} makes a repository and never stops it: `stopRepository(tester, '
              'repository)` in a widget test (test/support/pump.dart), `repository.stopBackgroundWork()` elsewhere',
  ];
}

/// The places in a test file with goldens that open a workspace for a widget test (`runAsync`) and do not wait for
/// its lint. The sidebar's foot draws lint's count, so the golden then depends on how fast the computer is: it passes
/// on one and fails now and then on another (test/README.md). One that stops the repository in there draws nothing.
List<String> unwaitedLintProblems(String root) {
  final problems = <String>[];
  final files =
      Directory('$root/test')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('_test.dart') && !f.path.endsWith('/boundary_test.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    final text = f.readAsStringSync();
    if (!text.contains('matchesGoldenFile(')) continue;
    for (final m in RegExp(r'\brunAsync\(').allMatches(text)) {
      var end = m.end;
      for (var depth = 1; depth > 0 && end < text.length; end++) {
        if (text[end] == '(') depth++;
        if (text[end] == ')') depth--;
      }
      final call = text.substring(m.start, end);
      if (!RegExp(r'\w\.open\(').hasMatch(call) || call.contains(RegExp('problemsReady|stopBackgroundWork'))) continue;
      problems.add(
        '${f.path.substring(root.length + 1)}:${_lineOf(text, m.start)}: opens a workspace and does not wait for its '
        'lint, which the goldens draw: `openRepository(tester, repository, folder)` (test/support/pump.dart)',
      );
    }
  }
  return problems;
}

/// The comment lines under `lib/` wider than [limit] columns.
List<String> commentWidthProblems(String root, {int limit = columnLimit}) => [
  for (final MapEntry(key: path, value: text) in libFiles(root).entries)
    for (final (k, line) in text.split('\n').indexed)
      if (line.trimLeft().startsWith('//') && line.runes.length > limit)
        '$path:${k + 1}: a comment ${line.runes.length} columns wide, over $limit: wrap it (the formatter does not)',
];

int _lineOf(String text, int offset) => '\n'.allMatches(text.substring(0, offset)).length + 1;

// ---------------------------------------------------------------------------------------------------------------------

void main() {
  final app = Directory.current.path;

  /// A package in a temp folder with [files] (path from its root to text).
  String package(Map<String, String> files) {
    final tmp = Directory.systemTemp.createTempSync('tks_app_boundary_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    for (final MapEntry(key: path, value: text) in files.entries) {
      File('${tmp.path}/$path')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    return tmp.path;
  }

  group('OS calls are made in data/platform.dart', () {
    test('the app', () => expect(osCallProblems(app), isEmpty));

    test('the check catches a channel, a process and a file dialog elsewhere, and a stale exception', () {
      final root = package({
        platformFile: "const c = MethodChannel('x');\n",
        'lib/issues/a.dart': "import 'package:file_selector/file_selector.dart';\nfinal c = MethodChannel('y');\n",
        'lib/shell/b.dart': "void f() {\n  Process.run('open', []);\n}\n",
        'lib/library/stat.dart': "final r = Process.runSync('stat', []);\n",
        'lib/home/clean.dart': '// Process.run is only named here: MethodChannel too.\n',
      });
      final problems = osCallProblems(
        root,
        allowed: const {'lib/library/stat.dart': 'reads birth times', 'lib/home/clean.dart': 'no longer calls'},
      );
      expect(problems, hasLength(4));
      expect(problems[0], startsWith('lib/issues/a.dart:1: "package:file_selector/" is an OS call'));
      expect(problems[1], startsWith('lib/issues/a.dart:2: "MethodChannel(" is an OS call'));
      expect(problems[2], startsWith('lib/shell/b.dart:2: "Process.run(" is an OS call'));
      expect(problems[3], 'lib/home/clean.dart makes no OS call any more: take it out of osCallsElsewhere');
    });
  });

  group('the time comes from the repository\'s clock', () {
    test('the app', () => expect(wallClockProblems(app), isEmpty));

    test('the check catches a read of the wall clock, and a stale exception', () {
      final root = package({
        'lib/issues/row.dart': 'final a = 1;\nfinal now = DateTime.now();\n',
        'lib/data/temp.dart': 'final n = DateTime.now().microsecondsSinceEpoch;\n',
        'lib/home/clean.dart': 'final d = DateTime.parse(\'2026-11-10\'); // not DateTime.now\n',
      });
      expect(wallClockProblems(root, allowed: const {'lib/data/temp.dart': 'a name', 'lib/home/clean.dart': 'stale'}), [
        startsWith('lib/issues/row.dart:2: reads the wall clock'),
        'lib/home/clean.dart reads no wall clock any more: take it out of wallClockReads',
      ]);
    });
  });

  group('a test stops the repository it made before its folders go', () {
    test('the app', () => expect(unstoppedRepositoryProblems(app), isEmpty));

    test('the check catches a repository nothing stops, and leaves one that is stopped and a PictureRecorder', () {
      final root = package({
        'test/left_test.dart': 'final c = WorkspaceRepository(supportDir: dir);\n',
        'test/recorded_test.dart': 'final rec = Recorder(dir);\n',
        'test/stopped_test.dart': 'final c = WorkspaceRepository();\naddTearDown(() => stopRepository(tester, c));\n',
        'tool/drawn_test.dart': 'final rec = ui.PictureRecorder();\n',
      });
      expect(unstoppedRepositoryProblems(root), [
        startsWith('test/left_test.dart makes a repository and never stops it'),
        startsWith('test/recorded_test.dart makes a repository and never stops it'),
      ]);
    });
  });

  group('a test with goldens waits for lint when it opens a workspace', () {
    test('the app', () => expect(unwaitedLintProblems(app), isEmpty));

    test('the check catches both ways of writing it, and leaves one that waits, one that stops it, and no golden', () {
      const golden = "await expectLater(f, matchesGoldenFile('goldens/a.png'));\n";
      final root = package({
        'test/block_test.dart': 'await tester.runAsync(() async {\n  await c.open(ws);\n});\n$golden',
        'test/line_test.dart': '\nawait tester.runAsync(() => c.open(temp(copyFixture)));\n$golden',
        'test/no_golden_test.dart': 'await tester.runAsync(() => c.open(ws));\n',
        'test/stopped_test.dart':
            'await tester.runAsync(() async {\n  await c.open(ws);\n  await c.stopBackgroundWork();\n});\n$golden',
        'test/waited_test.dart':
            'await tester.runAsync(() async {\n  await c.open(ws);\n  await c.problemsReady;\n});\n$golden',
      });
      expect(unwaitedLintProblems(root), [
        startsWith('test/block_test.dart:1: opens a workspace and does not wait'),
        startsWith('test/line_test.dart:2: opens a workspace and does not wait'),
      ]);
    });
  });

  group('no comment is wider than the page', () {
    test('the app', () => expect(commentWidthProblems(app), isEmpty));

    test('the check catches a long comment, counting characters (a ⌘ is one column), and leaves a long string', () {
      final root = package({
        'lib/a.dart': '/// ${'x' * 117}\n/// ${'⌘' * 116}\n  // ${'y' * 116}\nconst s = \'${'z' * 130}\';\n',
      });
      expect(commentWidthProblems(root), [
        startsWith('lib/a.dart:1: a comment 121 columns wide, over 120'),
        startsWith('lib/a.dart:3: a comment 121 columns wide'),
      ]);
    });
  });

  group('a rules file imports no widget library', () {
    test('the app', () => expect(rulesImportProblems(app), isEmpty));

    test('the check catches widgets and material in a rules file, and leaves services and other files alone', () {
      final root = package({
        'lib/issues/issue_rules.dart':
            "import 'package:flutter/services.dart';\nimport 'package:flutter/widgets.dart';\n",
        'lib/home/home_rules.dart': "import 'package:flutter/material.dart';\n",
        'lib/home/home_page.dart': "import 'package:flutter/widgets.dart';\n",
      });
      expect(rulesImportProblems(root), [
        startsWith('lib/home/home_rules.dart: imports package:flutter/material.dart: a rules file'),
        startsWith('lib/issues/issue_rules.dart: imports package:flutter/widgets.dart: a rules file'),
      ]);
    });
  });

  group('rules and view models have tests', () {
    test('the app', () => expect(untestedProblems(app), isEmpty));

    test('the check catches one with no test, one on the baseline that has a test, and one that is gone', () {
      final root = package({
        'lib/issues/issue_rules.dart': '',
        'lib/home/home_rules.dart': '',
        'lib/start/start_rules.dart': '',
        'lib/issues/issue_list_view_model.dart': '',
        'lib/shell/shell_view_model.dart': '',
        'test/rules/issue_rules_test.dart': '',
        'test/rules/start_rules_test.dart': '',
        'test/view_models/shell_view_model_test.dart': '',
      });
      final problems = untestedProblems(
        root,
        rules: const {'lib/start/start_rules.dart', 'lib/old/old_rules.dart'},
        viewModels: const {},
      );
      expect(problems.toSet(), {
        'lib/home/home_rules.dart has no test/rules/home_rules_test.dart: write it',
        'lib/start/start_rules.dart has test/rules/start_rules_test.dart now: take it out of rulesWithoutTests',
        'lib/old/old_rules.dart is gone: take it out of rulesWithoutTests',
        'lib/issues/issue_list_view_model.dart has no test/view_models/issue_list_view_model_test.dart: write it',
      });
    });
  });

  group('a folder imports only the folders the table gives it', () {
    test('the app', () => expect(folderImportProblems(app), isEmpty));

    test('the check catches a new edge (relative or by package), a folder the table lacks, and a stale edge', () {
      final root = package({
        'lib/main.dart': "import 'shell/shell.dart';\n",
        'lib/shell/shell.dart': "import '../common/theme.dart';\nimport 'nav.dart';\npart 'shell_parts.dart';\n",
        'lib/shell/nav.dart': '',
        'lib/common/theme.dart': "import 'package:tickify_app/issues/issue_rules.dart';\n",
        'lib/issues/issue_rules.dart': "import 'package:tickify_core/tickify_core.dart';\nimport 'dart:io';\n",
        'lib/fresh/fresh.dart': "import '../common/theme.dart';\n",
      });
      final problems = folderImportProblems(
        root,
        table: const {
          '(lib)': {'shell'},
          'shell': {'common', 'issues'},
          'common': {},
          'issues': {},
        },
      );
      expect(problems, [
        startsWith(
          'lib/common/theme.dart: imports package:tickify_app/issues/issue_rules.dart: common/ does not import '
          'issues/ today. Add \'issues\' to \'common\' in folderImports if the dependency is intended',
        ),
        startsWith('lib/fresh/fresh.dart: imports ../common/theme.dart: fresh/ does not import common/ today'),
        'shell/ no longer imports issues/: take \'issues\' out of \'shell\' in folderImports',
      ]);
    });
  });

  group('a file stays within $lineLimit lines', () {
    test('the app', () => expect(lengthProblems(app), isEmpty));

    test('the check catches a new long file, a listed one that grew, one that is short now, and one that is gone', () {
      String lines(int n) => 'x\n' * n;
      final root = package({
        'lib/a.dart': lines(4),
        'lib/shell/new_long.dart': lines(6),
        'lib/shell/grew.dart': lines(9),
        'lib/shell/shrank.dart': lines(7),
        'lib/shell/short_now.dart': lines(5),
      });
      final problems = lengthProblems(
        root,
        limit: 5,
        baseline: const {
          'lib/shell/grew.dart': 8,
          'lib/shell/shrank.dart': 8,
          'lib/shell/short_now.dart': 8,
          'lib/shell/gone.dart': 8,
        },
      );
      expect(problems, [
        'lib/shell/grew.dart grew from 8 to 9 lines: it is over 5 already and may only get shorter',
        startsWith('lib/shell/new_long.dart is 6 lines, over 5: split it'),
        'lib/shell/short_now.dart is 5 lines, within 5 now: take it out of longFiles',
        'lib/shell/gone.dart is gone: take it out of longFiles',
      ]);
    });
  });
}
