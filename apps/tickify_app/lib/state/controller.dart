import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import 'loader.dart';

/// The app's single source of state (TDP TD-10): the current workspace snapshot, loaded in a background isolate
/// through the cache (TD-12). Widgets listen and read slices.
class WorkspaceController extends ChangeNotifier {
  /// Creates a controller. [supportDir] defaults to `~/Library/Application Support/TickifyAI` (tests pass a temp dir).
  WorkspaceController({String? supportDir}) : supportDir = supportDir ?? appSupportDir();

  /// Where caches and preferences live.
  final String supportDir;

  /// The open workspace's root, if any.
  String? root;

  /// The current snapshot.
  Workspace? workspace;

  /// How the last load went.
  LoadStats? lastLoad;

  /// Whether a load is running.
  bool loading = false;

  /// The last load error, if any.
  Object? error;

  String get _prefsPath => p.join(supportDir, 'prefs.json');

  /// The workspace opened last time, if it still exists.
  String? lastRoot() {
    try {
      final j = jsonDecode(File(_prefsPath).readAsStringSync()) as Map<String, Object?>;
      final r = j['lastWorkspace'] as String?;
      return r != null && Directory(r).existsSync() ? r : null;
    } on Object {
      return null;
    }
  }

  /// Opens [folder]: loads it in a background isolate (cache-backed) and remembers it.
  Future<void> open(String folder) async {
    final r = p.normalize(p.absolute(folder));
    loading = true;
    error = null;
    notifyListeners();
    try {
      final cache = cachePathFor(r, baseDir: supportDir);
      final loaded = await Isolate.run(() => loadWithCache(r, cache));
      root = r;
      workspace = loaded.workspace;
      lastLoad = loaded.stats;
      Directory(supportDir).createSync(recursive: true);
      File(_prefsPath).writeAsStringSync(jsonEncode({'lastWorkspace': r}));
    } on Object catch (e) {
      error = e;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Loads the current workspace again (cache-backed).
  Future<void> reload() async {
    if (root != null) await open(root!);
  }

  /// Replaces the snapshot (the watcher, TAI-042).
  void replace(Workspace ws) {
    workspace = ws;
    notifyListeners();
  }
}
