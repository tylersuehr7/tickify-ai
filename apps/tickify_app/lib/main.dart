import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'application/application.dart';
import 'application/ui/theme.dart';
import 'application/ui/widgets.dart';
import 'state/controller.dart';
import 'state/nav.dart';
import 'state/watcher.dart';
import 'views/main_views.dart';
import 'views/shell.dart';

/// Env: `TICKIFY_OPEN=<folder>` opens it; `TICKIFY_SUPPORT_DIR` replaces the support folder (cache, prefs).
/// `TICKIFY_BENCH` modes print `TKS <json>` lines and exit (driven by `tool/bench-app.py`): `1` open timings, `watch`
/// live reload from real `tickify set`s, `scroll` frame timings, `idle` memory once search and lint have settled.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final controller = WorkspaceController(supportDir: env['TICKIFY_SUPPORT_DIR']);
  final folder = env['TICKIFY_OPEN'] ?? controller.lastRoot();
  if (env['TICKIFY_BENCH'] == 'watch' && folder != null) {
    unawaited(
      runZonedGuarded(() => _benchWatch(controller, folder, env['TICKIFY_BENCH_ISSUE']!), (e, s) {
        stdout.writeln('TKS {"error": "${'$e'.replaceAll('"', "'")}"}');
        exit(1);
      }),
    );
    return;
  }
  if (env['TICKIFY_BENCH'] == '1' && folder != null) {
    final sw = Stopwatch()..start();
    await controller.open(folder);
    final total = sw.elapsedMicroseconds / 1000;
    final s = controller.lastLoad!;
    stdout.writeln(
      'TKS ${jsonEncode({'open_ms': total, 'load_ms': s.ms, 'parsed': s.parsed, 'cached': s.cached, 'files': s.files, 'issues': controller.workspace?.issues.length, 'rss_mb': ProcessInfo.currentRss / 1048576})}',
    );
    exit(0);
  }
  if (env['TICKIFY_BENCH'] == 'scroll' && folder != null) {
    final nav = Nav();
    runApp(
      TickifyApp(
        home: Shell(
          controller: controller,
          nav: nav,
          main: mainViews(controller, nav, () => Home(controller: controller)),
        ),
      ),
    );
    await controller.open(folder);
    nav.go(ProjectTarget(env['TICKIFY_BENCH_PROJECT']!));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    final sc = controller.debugActiveScroll!;
    final max = sc.position.maxScrollExtent;
    await sc.animateTo(max, duration: const Duration(seconds: 3), curve: Curves.linear);
    await sc.animateTo(0, duration: const Duration(seconds: 3), curve: Curves.linear);
    await sc.animateTo(max, duration: const Duration(milliseconds: 900), curve: Curves.easeOut);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    final hz = PlatformDispatcher.instance.views.first.display.refreshRate;
    final budget = 1e6 / hz;
    final build = timings.map((t) => t.buildDuration.inMicroseconds / 1000).toList()..sort();
    final raster = timings.map((t) => t.rasterDuration.inMicroseconds / 1000).toList()..sort();
    double pct(List<double> xs, double q) => xs[((xs.length - 1) * q).round()];
    await Future<void>.delayed(const Duration(seconds: 3));
    stdout.writeln(
      'TKS ${jsonEncode({
        'refresh_hz': hz,
        'rows': controller.workspace!.issues.values.where((i) => i.projectId == env['TICKIFY_BENCH_PROJECT']).length,
        'frames': timings.length,
        'over_budget': timings.where((t) => t.buildDuration.inMicroseconds > budget || t.rasterDuration.inMicroseconds > budget).length,
        'over_8_33ms': timings.where((t) => t.buildDuration.inMicroseconds > 8333 || t.rasterDuration.inMicroseconds > 8333).length,
        'build_ms': {'p50': pct(build, .5), 'p99': pct(build, .99), 'max': build.last},
        'raster_ms': {'p50': pct(raster, .5), 'p99': pct(raster, .99), 'max': raster.last},
        'idle_rss_mb': ProcessInfo.currentRss / 1048576,
      })}',
    );
    exit(0);
  }
  final nav = Nav();
  runApp(
    TickifyApp(
      home: Shell(
        controller: controller,
        nav: nav,
        main: mainViews(controller, nav, () => Home(controller: controller)),
      ),
    ),
  );
  if (env['TICKIFY_BENCH'] == 'idle' && folder != null) {
    unawaited(_benchIdle(controller, nav, folder, env['TICKIFY_BENCH_PROJECT']!));
    return;
  }
  WorkspaceWatcher? watcher;
  // Reconcile on window focus (TD-11).
  AppLifecycleListener(onResume: () => watcher?.reconcile(), onShow: () => watcher?.reconcile());
  if (folder != null) await controller.open(folder);
  controller.addListener(() {
    if (controller.root != null && watcher?.controller.root != controller.root) {
      watcher?.stop();
      watcher = WorkspaceWatcher(controller)..start();
    }
  });
  if (controller.root != null) watcher = WorkspaceWatcher(controller)..start();
}

/// The M4 home until the shell lands (TAI-043): open a workspace and see what loaded.
class Home extends StatelessWidget {
  /// Creates the home.
  const Home({super.key, required this.controller});

  /// The app state.
  final WorkspaceController controller;

  Future<void> _pick() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Open workspace');
    if (dir != null) await controller.open(dir);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ws = controller.workspace;
        return Padding(
          padding: const EdgeInsets.all(TickityThemeTokens.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const TText('TickifyAI', kind: TextKind.title),
                  const SizedBox(width: TickityThemeTokens.s5),
                  TButton('Open workspace…', kind: ButtonKind.primary, onPressed: controller.loading ? null : _pick),
                ],
              ),
              const SizedBox(height: TickityThemeTokens.s5),
              if (controller.loading) const TText('Loading…', kind: TextKind.dim),
              if (controller.error != null)
                TText('Could not open: ${controller.error}', color: TickifyTheme.of(context).danger),
              if (ws != null) ...[
                TText(ws.info.title ?? controller.root!, kind: TextKind.heading),
                TText(controller.root!, kind: TextKind.mono),
                const SizedBox(height: TickityThemeTokens.s3),
                TText(
                  '${ws.teams.length} teams · ${ws.projects.length} projects · ${ws.issues.length} issues'
                  '${ws.info.writable ? '' : ' · read-only: ${ws.info.notWritableReason}'}',
                  kind: TextKind.dim,
                ),
                TText('loaded in ${controller.lastLoad}', kind: TextKind.small),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// The app as used: shell, a project list on screen, the watcher running, search indexed and lint done; then idle.
Future<void> _benchIdle(WorkspaceController controller, Nav nav, String folder, String project) async {
  final sw = Stopwatch()..start();
  await controller.open(folder);
  WorkspaceWatcher(controller).start();
  nav.go(ProjectTarget(project));
  await controller.searchSynced;
  await controller.problemsReady;
  // Settled: the harness samples the footprint from outside after a while, then ends the process.
  stdout.writeln(
    'TKS ${jsonEncode({'settled_ms': sw.elapsedMilliseconds, 'issues': controller.workspace!.issues.length, 'problems': controller.problems?.length})}',
  );
  await stdout.flush();
  await Future<void>.delayed(const Duration(minutes: 2));
  exit(0);
}

Future<void> _benchWatch(WorkspaceController controller, String folder, String id) async {
  await controller.open(folder);
  WorkspaceWatcher(controller).start();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  for (var k = 0; k < 10; k++) {
    final status = controller.workspace?.issue(id)?.status == 'Todo' ? 'Backlog' : 'Todo'; // always a real change
    final done = Completer<void>();
    void l() {
      if (controller.workspace?.issue(id)?.status == status && !done.isCompleted) done.complete();
    }

    controller.addListener(l);
    final sw = Stopwatch()..start();
    final r = await Process.run('tickify', ['set', id, 'status', status, '--workspace', folder, '--as', 'Tyler']);
    if (r.exitCode != 0) throw StateError('tickify failed: ${r.stdout}${r.stderr}');
    final cli = sw.elapsedMicroseconds / 1000;
    await done.future.timeout(const Duration(seconds: 5));
    controller.removeListener(l);
    stdout.writeln('TKS ${jsonEncode({'run': k, 'cli_ms': cli, 'visible_ms': sw.elapsedMicroseconds / 1000})}');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  exit(0);
}
