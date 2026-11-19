// Parses every note under a folder and prints counts by kind and every problem.
//   dart run tool/parse_stats.dart <folder>
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args.single);
  final sw = Stopwatch()..start();
  final kinds = <NoteKind, int>{};
  final problems = <Problem>[];
  for (final e in (await fs.list()).where((e) => e.path.endsWith('.md'))) {
    final n = parseNote(e.path, (await fs.read(e.path))!);
    kinds[n.kind] = (kinds[n.kind] ?? 0) + 1;
    problems.addAll(n.problems);
  }
  stdout.writeln('parsed ${kinds.values.fold(0, (a, b) => a + b)} files in ${sw.elapsedMilliseconds} ms');
  for (final k in NoteKind.values) {
    if (kinds[k] != null) stdout.writeln('  ${k.name}: ${kinds[k]}');
  }
  stdout.writeln('problems: ${problems.length}');
  for (final p in problems) {
    stdout.writeln('  $p');
  }
}
