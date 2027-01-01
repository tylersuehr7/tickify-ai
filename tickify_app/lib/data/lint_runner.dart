import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

import 'workspace_loader.dart';

/// Runs lint over the workspace on disk (PRD LT-1) in a background isolate: at once when a workspace opens, and
/// [delay] after the last change, so a burst of agent writes lints once. A run that a newer one overtook is dropped.
class LintRunner {
  /// Creates the runner; [onProblems] gets each result that is still current.
  LintRunner({required this.supportDir, required this.onProblems});

  /// Where the workspace cache lives.
  final String supportDir;

  /// Called with the problems of the latest run.
  final void Function(List<Problem> problems) onProblems;

  /// How long after the last change the next run waits.
  Duration delay = const Duration(milliseconds: 300);

  Timer? _timer;
  String? _root;
  var _run = 0;
  Completer<void>? _done;
  Future<void> _inFlight = Future.value();

  /// Completes when the run that was pending at the time of the call is in.
  Future<void> get ready => _done?.future ?? Future.value();

  /// Lints [root], now when [immediately], else after [delay]. A pending run is replaced.
  void schedule(String root, {required DateTime Function() now, bool immediately = false}) {
    _root = root;
    _timer?.cancel();
    if (_done == null || _done!.isCompleted) _done = Completer<void>();
    final done = _done!;
    _timer = Timer(immediately ? Duration.zero : delay, () async {
      final run = ++_run;
      final work = _lintInIsolate(root, cachePathFor(root, baseDir: supportDir), now());
      _inFlight = Future.wait([_inFlight, work.then((_) {}, onError: (_) {})]);
      try {
        final problems = await work;
        if (run == _run && _root == root) onProblems(problems);
      } on Object catch (e) {
        if (Directory(root).existsSync()) debugPrint('lint failed: $e');
      }
      if (run == _run && !done.isCompleted) done.complete();
    });
  }

  /// Drops the pending run and the result of one still running (the workspace was closed); [ready] completes.
  void cancel() {
    _timer?.cancel();
    _root = null;
    _run++;
    if (_done case final done? when !done.isCompleted) done.complete();
  }

  /// Drops the pending run and waits for the ones in flight: a run that was dropped still reads the workspace and
  /// writes its cache until it ends. After this nothing of the runner touches either.
  Future<void> stop() {
    cancel();
    return _inFlight;
  }

  /// Stops any pending run.
  void dispose() => _timer?.cancel();

  // Static, so the isolate's closure captures only its arguments.
  static Future<List<Problem>> _lintInIsolate(String root, String cache, DateTime now) =>
      Isolate.run(() => lintFromDisk(root, cache, now));
}
