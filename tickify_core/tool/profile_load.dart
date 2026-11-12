// Times the phases of loading a workspace: list, read, parse, build+index, and a full lint.
//   dart run tool/profile_load.dart <folder>
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args.single);
  final sw = Stopwatch()..start();
  double lap() {
    final t = sw.elapsedMicroseconds / 1000;
    sw.reset();
    return t;
  }

  final entries = await fs.list();
  final tList = lap();
  final texts = <String, String>{};
  for (final e in entries) {
    texts[e.path] = (await fs.read(e.path))!;
  }
  final tRead = lap();
  for (final e in texts.entries.where((e) => e.key.endsWith('.md'))) {
    parseNote(e.key, e.value);
  }
  final tParse = lap();
  final ws = buildWorkspace(texts);
  final tBuild = lap();
  final p = ws.project(ws.projects.keys.first)!;
  nextIssue(ws, p, now: DateTime.now());
  final tNext = lap();
  stdout.writeln(
    'files ${entries.length}: list ${tList.toStringAsFixed(1)} ms, read ${tRead.toStringAsFixed(1)}, '
    'parse ${tParse.toStringAsFixed(1)}, build+index (parses again) ${tBuild.toStringAsFixed(1)}, next ${tNext.toStringAsFixed(1)}',
  );
}
