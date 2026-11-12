import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'application/application.dart';
import 'application/settings.dart';
import 'data/workspace_repository.dart';
import 'data/workspace_watcher.dart';
import 'home/home_page.dart';
import 'shell/main_views.dart';
import 'shell/nav.dart';
import 'shell/shell.dart';

/// Env: `TICKIFY_OPEN=<folder>` opens it; `TICKIFY_SUPPORT_DIR` replaces the support folder (cache, prefs).
/// `TICKIFY_BENCH` modes print `TKS <json>` lines and exit (driven by `tool/bench-app.py`): `1` open timings, `watch`
/// live reload from real `tickify set`s, `scroll` frame timings, `idle` memory once search and lint have settled.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final env = Platform.environment;
  final repository = WorkspaceRepository(supportDir: env['TICKIFY_SUPPORT_DIR']);
  final folder = env['TICKIFY_OPEN'] ?? repository.recents.last();

  if (env['TICKIFY_BENCH'] == 'watch' && folder != null) {
    unawaited(
      runZonedGuarded(() => _benchWatch(repository, folder, env['TICKIFY_BENCH_ISSUE']!), (e, s) {
        stdout.writeln('TKS {"error": "${'$e'.replaceAll('"', "'")}"}');
        exit(1);
      }),
    );
    return;
  }

  if (env['TICKIFY_BENCH'] == '1' && folder != null) {
    final sw = Stopwatch()..start();
    await repository.open(folder);
    final total = sw.elapsedMicroseconds / 1000;
    final s = repository.lastLoad!;
    stdout.writeln(
      'TKS ${jsonEncode({'open_ms': total, 'load_ms': s.ms, 'parsed': s.parsed, 'cached': s.cached, 'files': s.files, 'issues': repository.workspace?.issues.length, 'rss_mb': ProcessInfo.currentRss / 1048576})}',
    );
    exit(0);
  }

  if (env['TICKIFY_BENCH'] == 'scroll' && folder != null) {
    final nav = Nav();
    runApp(
      TickifyApp(
        home: Shell(
          repository: repository,
          nav: nav,
          main: mainViews(repository, nav, () => Home(repository: repository, nav: nav)),
        ),
      ),
    );
    await repository.open(folder);
    nav.go(ProjectTarget(env['TICKIFY_BENCH_PROJECT']!));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    final sc = nav.memory.debugActiveScroll!;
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
        'rows': repository.workspace!.issues.values.where((i) => i.projectId == env['TICKIFY_BENCH_PROJECT']).length,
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
      settings: AppSettings(file: '${repository.supportDir}/appearance.json'),
      home: Shell(
        repository: repository,
        nav: nav,
        main: mainViews(repository, nav, () => Home(repository: repository, nav: nav)),
      ),
    ),
  );

  if (env['TICKIFY_BENCH'] == 'idle' && folder != null) {
    unawaited(_benchIdle(repository, nav, folder, env['TICKIFY_BENCH_PROJECT']!));
    return;
  }

  WorkspaceWatcher? watcher;
  AppLifecycleListener(onResume: () => watcher?.reconcile(), onShow: () => watcher?.reconcile());

  if (folder != null) {
    await repository.open(folder);
  }

  repository.addListener(() {
    if (repository.root != null && watcher?.repository.root != repository.root) {
      watcher?.stop();
      watcher = WorkspaceWatcher(repository)..start();
    }
  });

  if (repository.root != null) {
    watcher = WorkspaceWatcher(repository)..start();
  }
}

/// The app as used: shell, a project list on screen, the watcher running, search indexed and lint done; then idle.
Future<void> _benchIdle(WorkspaceRepository repository, Nav nav, String folder, String project) async {
  final sw = Stopwatch()..start();
  await repository.open(folder);
  WorkspaceWatcher(repository).start();
  nav.go(ProjectTarget(project));
  await repository.searchSynced;
  await repository.problemsReady;
  // Settled: the harness samples the footprint from outside after a while, then ends the process.
  stdout.writeln(
    'TKS ${jsonEncode({'settled_ms': sw.elapsedMilliseconds, 'issues': repository.workspace!.issues.length, 'problems': repository.problems?.length})}',
  );
  await stdout.flush();
  await Future<void>.delayed(const Duration(minutes: 2));
  exit(0);
}

Future<void> _benchWatch(WorkspaceRepository repository, String folder, String id) async {
  await repository.open(folder);
  WorkspaceWatcher(repository).start();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  for (var k = 0; k < 10; k++) {
    final status = repository.workspace?.issue(id)?.status == 'Todo' ? 'Backlog' : 'Todo'; // always a real change
    final done = Completer<void>();

    void l() {
      if (repository.workspace?.issue(id)?.status == status && !done.isCompleted) done.complete();
    }

    repository.addListener(l);
    final sw = Stopwatch()..start();
    final r = await Process.run('tickify', ['set', id, 'status', status, '--workspace', folder, '--as', 'Tyler']);
    if (r.exitCode != 0) throw StateError('tickify failed: ${r.stdout}${r.stderr}');
    final cli = sw.elapsedMicroseconds / 1000;
    await done.future.timeout(const Duration(seconds: 5));
    repository.removeListener(l);
    stdout.writeln('TKS ${jsonEncode({'run': k, 'cli_ms': cli, 'visible_ms': sw.elapsedMicroseconds / 1000})}');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  exit(0);
}
