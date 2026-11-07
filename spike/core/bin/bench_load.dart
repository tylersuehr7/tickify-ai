// TAI-010: time opening a workspace inside a background isolate, as the app will (TD-10).
//   bench_load <workspace> cold            no cache
//   bench_load <workspace> prime <cache>   cold + write the cache (setup, not a budget)
//   bench_load <workspace> warm  <cache>   cache present, nothing changed
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:tks_spike_core/spike_core.dart';

Future<void> main(List<String> args) async {
  final root = Directory(args[0]).absolute.path;
  final mode = args[1];
  final cache = args.length > 2 ? args[2] : null;
  final sw = Stopwatch()..start();
  final loaded = await Isolate.run(() => load(root,
      cachePath: mode == 'cold' ? null : cache, writeCache: mode == 'prime'));
  final total = sw.elapsedMicroseconds / 1000;
  final problems = loaded.notes.fold<int>(0, (a, n) => a + n.problems.length);
  stdout.writeln(jsonEncode({
    'mode': mode, 'total_ms': total, 'phases_ms': loaded.ms.map((k, v) => MapEntry(k, double.parse(v.toStringAsFixed(1)))),
    'notes': loaded.notes.length, 'issues': loaded.index.byId.length, 'parsed': loaded.parsed,
    'from_cache': loaded.fromCache, 'problems': problems, 'max_rss_mb': (ProcessInfo.maxRss / 1048576).toStringAsFixed(1),
  }));
}
