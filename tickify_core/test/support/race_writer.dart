// TAI-032 race test child: applies [count] Log appends to one issue, retrying contention, and prints how many it
// wrote and how many attempts were rejected for contention.
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args[0]);
  final name = args[1], count = int.parse(args[2]);
  var ws = await loadWorkspace(fs);
  final clock = Clock.system();
  var written = 0, contention = 0;
  for (var k = 0; k < count; k++) {
    while (true) {
      final r = await apply(fs, ws, AppendLog('ORB-007', '$name-$k'), Agent('race', name), clock: clock);
      if (r is Applied) {
        ws = r.workspace;
        written++;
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
  stdout.writeln('$name written=$written contention=$contention');
}
