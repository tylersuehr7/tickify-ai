// TAI-033 concurrency child: creates [count] issues in team ORB's Triage, retrying contention.
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args[0]);
  final name = args[1], count = int.parse(args[2]);
  var ws = await loadWorkspace(fs);
  var created = 0, contention = 0;
  for (var k = 0; k < count; k++) {
    while (true) {
      final r = await apply(
        fs,
        ws,
        CreateIssue('ORB', 'From $name number $k'),
        Agent('race', name),
        clock: Clock.system(),
      );
      if (r is Applied) {
        ws = r.workspace;
        created++;
        break;
      }
      if (r is Rejected && r.problem.code == 'contention') {
        contention++;
        ws = await loadWorkspace(fs);
        continue;
      }
      stderr.writeln('unexpected: $r');
      exit(1);
    }
  }
  stdout.writeln('$name created=$created contention=$contention');
}
