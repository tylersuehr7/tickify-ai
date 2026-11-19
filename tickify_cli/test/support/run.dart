import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tickify_cli/tickify_cli.dart';
import 'package:tickify_core/tickify_core.dart';

/// The fixed time CLI tests run at.
final testClock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

class _Collect implements StreamConsumer<List<int>> {
  final bytes = <int>[];
  @override
  Future<void> addStream(Stream<List<int>> s) => s.forEach(bytes.addAll);
  @override
  Future<void> close() async {}
}

/// The outcome of one in-process `tickify` run.
typedef Run = ({int exit, String out, String err});

/// Runs `tickify` in-process.
Future<Run> tickify(List<String> args, {String? cwd, Map<String, String> env = const {}}) async {
  final o = _Collect(), e = _Collect();
  final out = IOSink(o), err = IOSink(e);
  final code = await runCli(
    args,
    out: out,
    err: err,
    env: env,
    cwd: cwd ?? Directory.systemTemp.path,
    clock: testClock,
  );
  await out.flush();
  await err.flush();
  await out.close();
  await err.close();
  return (exit: code, out: utf8.decode(o.bytes), err: utf8.decode(e.bytes));
}

/// Parses a `--json` run's envelope.
Map<String, Object?> envelope(Run r) => jsonDecode(r.out) as Map<String, Object?>;

/// A temp copy of fixtures/[name], removed after the test.
String fixtureCopy([String name = 'vault-v2']) {
  final src = Directory('${Directory.current.path}/../fixtures/$name');
  final dst = Directory.systemTemp.createTempSync('tks_cli_');
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    final rel = f.path.substring(src.path.length + 1);
    File('${dst.path}/$rel')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(f.readAsBytesSync());
  }
  return dst.path;
}

/// A temp workspace: fixtures/lint/_base with the overlay in fixtures/lint/[name] applied (`_delete.txt` removes).
String lintFixtureCopy(String name) {
  final lint = '${Directory.current.path}/../fixtures/lint';
  final dst = Directory.systemTemp.createTempSync('tks_lintcli_');
  void copyTree(String src) {
    final d = Directory(src);
    if (!d.existsSync()) return;
    for (final f in d.listSync(recursive: true).whereType<File>()) {
      final rel = f.path.substring(src.length + 1);
      if (rel == '_delete.txt') {
        for (final line in f.readAsLinesSync().where((l) => l.isNotEmpty)) {
          final t = File('${dst.path}/$line');
          if (t.existsSync()) t.deleteSync();
        }
        continue;
      }
      File('${dst.path}/$rel')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(f.readAsBytesSync());
    }
  }

  copyTree('$lint/_base');
  copyTree('$lint/$name');
  return dst.path;
}
