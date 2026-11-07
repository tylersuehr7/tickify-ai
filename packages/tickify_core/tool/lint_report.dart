// Lints a workspace at the current time and prints every problem.
//   dart run tool/lint_report.dart <folder>
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final sw = Stopwatch()..start();
  final ws = await loadWorkspace(LocalFs(args.single));
  final loaded = sw.elapsedMilliseconds;
  final problems = lint(ws, now: DateTime.now());
  stdout.writeln(
    '${ws.notes.length} notes, ${ws.issues.length} issues, ${ws.teams.length} teams, '
    '${ws.projects.length} projects; load ${loaded} ms, lint ${sw.elapsedMilliseconds - loaded} ms; '
    'writable: ${ws.info.writable}${ws.info.notWritableReason == null ? '' : ' (${ws.info.notWritableReason})'}',
  );
  stdout.writeln('${problems.length} problems');
  for (final p in problems) {
    stdout.writeln('  ${p.severity.name}: $p');
  }
}
