// TAI-011 / TAI-012 spike app (throwaway). Measures launch-to-interactive, scrolling frame times,
// idle memory, and (TAI-012) typing latency in a live-styled Markdown field.
//
// Env: TKS_WORKSPACE (default spike/out/v1), TKS_LAUNCH_EPOCH_MS (set by the harness),
//      TKS_AUTOSCROLL=1 (scroll down and back, report frame timings, exit), TKS_EXIT_ON_READY=1,
//      TKS_MODE=editor (TAI-012 editor screen).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:tks_spike_core/spike_core.dart';

import 'editor.dart';
import 'multi.dart';

final env = Platform.environment;
final mainStart = DateTime.now().millisecondsSinceEpoch;

void report(Map<String, Object?> m) => stdout.writeln('TKS ${jsonEncode(m)}');

Future<void> main() async {
  mainStart; // force the lazy top-level initializer now
  WidgetsFlutterBinding.ensureInitialized();
  final root = env['TKS_WORKSPACE'] ?? '${Platform.environment['HOME']}/TopSecret/tickifyai/spike/out/v1';
  if (env['TKS_MODE'] == 'multi') {
    await runMulti();
    return;
  }
  if (env['TKS_MODE'] == 'editor') {
    runApp(const EditorSpikeApp());
    return;
  }
  final loaded = await Isolate.run(() => load(root));
  final issues = loaded.index.byId.values.toList()
    ..sort((a, b) => int.parse(a.id!.split('-')[1]).compareTo(int.parse(b.id!.split('-')[1])));
  runApp(SpikeApp(issues: issues));
}

const bg = Color(0xFF16171B), row = Color(0xFF1C1D22), fg = Color(0xFFE6E6E9), dim = Color(0xFF8A8F98);
const accent = Color(0xFF5E6AD2);

class SpikeApp extends StatefulWidget {
  final List<Note> issues;
  const SpikeApp({super.key, required this.issues});
  @override
  State<SpikeApp> createState() => _SpikeAppState();
}

class _SpikeAppState extends State<SpikeApp> {
  final controller = ScrollController();
  final timings = <FrameTiming>[];

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      await SchedulerBinding.instance.endOfFrame; // first frame with the list is on screen
      final ready = DateTime.now().millisecondsSinceEpoch;
      final launch = int.tryParse(env['TKS_LAUNCH_EPOCH_MS'] ?? '');
      report({
        'event': 'ready', 'launch_to_ready_ms': launch == null ? null : ready - launch,
        'main_to_ready_ms': ready - mainStart, 'issues': widget.issues.length,
        'refresh_hz': PlatformDispatcher.instance.views.first.display.refreshRate,
      });
      if (env['TKS_EXIT_ON_READY'] == '1') exit(0);
      if (env['TKS_AUTOSCROLL'] == '1') await autoscroll();
    });
  }

  Future<void> autoscroll() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    SchedulerBinding.instance.addTimingsCallback(timings.addAll);
    final max = controller.position.maxScrollExtent;
    // Fast scroll: 1,000 rows down in 2 s and back in 2 s, then a fling-speed pass.
    await controller.animateTo(max, duration: const Duration(seconds: 2), curve: Curves.linear);
    await controller.animateTo(0, duration: const Duration(seconds: 2), curve: Curves.linear);
    await controller.animateTo(max, duration: const Duration(milliseconds: 700), curve: Curves.easeOut);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    SchedulerBinding.instance.removeTimingsCallback(timings.addAll);
    final hz = PlatformDispatcher.instance.views.first.display.refreshRate;
    final budgetUs = 1e6 / hz;
    double ms(Duration d) => d.inMicroseconds / 1000;
    final build = timings.map((t) => ms(t.buildDuration)).toList()..sort();
    final raster = timings.map((t) => ms(t.rasterDuration)).toList()..sort();
    final total = timings.map((t) => t.totalSpan.inMicroseconds).toList();
    final overBudget = timings.where((t) => t.buildDuration.inMicroseconds > budgetUs || t.rasterDuration.inMicroseconds > budgetUs).length;
    double pct(List<double> xs, double p) => xs[((xs.length - 1) * p).round()];
    await Future<void>.delayed(const Duration(seconds: 3)); // idle
    report({
      'event': 'scroll', 'refresh_hz': hz, 'frames': timings.length, 'budget_ms': budgetUs / 1000,
      'frames_over_budget': overBudget,
      'frames_over_8_33ms': timings.where((t) => t.buildDuration.inMicroseconds > 8333 || t.rasterDuration.inMicroseconds > 8333).length,
      'frames_build_over_8_33ms': timings.where((t) => t.buildDuration.inMicroseconds > 8333).length,
      'build_ms': {'p50': pct(build, .5), 'p99': pct(build, .99), 'max': build.last},
      'raster_ms': {'p50': pct(raster, .5), 'p99': pct(raster, .99), 'max': raster.last},
      'total_span_ms_max': total.reduce((a, b) => a > b ? a : b) / 1000,
      'idle_rss_mb': ProcessInfo.currentRss / 1048576,
    });
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: accent,
      debugShowCheckedModeBanner: false,
      builder: (context, _) => Container(
        color: bg,
        child: DefaultTextStyle(
          style: const TextStyle(color: fg, fontSize: 13, fontFamily: '.AppleSystemUIFont'),
          child: ListView.builder(
            controller: controller,
            itemExtent: 34,
            itemCount: widget.issues.length,
            itemBuilder: (context, i) => IssueRow(note: widget.issues[i]),
          ),
        ),
      ),
    );
  }
}

const priorityGlyph = ['–', '!', '▲', '■', '▽'];

class IssueRow extends StatelessWidget {
  final Note note;
  const IssueRow({super.key, required this.note});
  @override
  Widget build(BuildContext context) {
    final crit = note.criteria;
    final done = crit.where((c) => c.checked).length;
    final p = (note.fm['priority'] as int?) ?? 0;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: row, borderRadius: BorderRadius.circular(4)),
      child: Row(children: [
        SizedBox(width: 22, child: Text(priorityGlyph[p], style: const TextStyle(color: dim))),
        SizedBox(width: 72, child: Text(note.id!, style: const TextStyle(color: dim, fontFeatures: [FontFeature.tabularFigures()]))),
        _StatusDot(status: note.status),
        const SizedBox(width: 8),
        Expanded(child: Text(note.title, overflow: TextOverflow.ellipsis, maxLines: 1)),
        for (final l in note.list('labels'))
          Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(border: Border.all(color: const Color(0xFF2E3038)), borderRadius: BorderRadius.circular(10)),
            child: Text(l, style: const TextStyle(color: dim, fontSize: 11)),
          ),
        SizedBox(width: 44, child: Text('M${(note.fm['milestone'] ?? '').toString().replaceAll('M', '')}', textAlign: TextAlign.right, style: const TextStyle(color: dim))),
        SizedBox(width: 44, child: Text('$done/${crit.length}', textAlign: TextAlign.right, style: const TextStyle(color: dim))),
        SizedBox(width: 22, child: Text(note.fm.containsKey('claimed_by') ? '◉' : '', textAlign: TextAlign.right, style: const TextStyle(color: accent))),
      ]),
    );
  }
}

class _StatusDot extends StatelessWidget {
  final String status;
  const _StatusDot({required this.status});
  @override
  Widget build(BuildContext context) {
    final c = switch (status) {
      'Done' => const Color(0xFF5E6AD2), 'In Review' => const Color(0xFF26B5CE), 'In Progress' => const Color(0xFFF2C94C),
      'Canceled' => const Color(0xFF6B6F76), 'Todo' => const Color(0xFFB4B8BF), _ => const Color(0xFF4B4F57),
    };
    return Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 2)));
  }
}
