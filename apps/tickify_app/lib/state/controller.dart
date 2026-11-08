import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../views/issue_query.dart';
import 'loader.dart';
import 'search.dart';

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
    // Resolve symlinks: FSEvents reports real paths (e.g. /private/var for /var), and the watcher compares against root.
    final abs = p.normalize(p.absolute(folder));
    final r = Directory(abs).existsSync() ? Directory(abs).resolveSymbolicLinksSync() : abs;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final cache = cachePathFor(r, baseDir: supportDir);
      final loaded = await Isolate.run(() => loadWithCache(r, cache));
      root = r;
      workspace = loaded.workspace;
      lastLoad = loaded.stats;
      if (search?.cachePath != cache) {
        unawaited(search?.close());
        search = SearchIndex(cache);
      }
      searchSynced = search!.sync(loaded.workspace);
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

  /// Per-view display options (filters, grouping), by view key. Kept for the session.
  final viewOptions = <String, IssueQuery>{};

  /// Full-text search over the open workspace (UX-10), kept current on open and on every [replace].
  SearchIndex? search;

  /// Completes when the search index has caught up with the last [open] or [replace].
  Future<void> searchSynced = Future.value();

  /// Per-view scroll offsets, by view key (kept across reloads and navigation).
  final scrollOffsets = <String, double>{};

  /// The tab each page last showed, by view key (a milestone's Overview or Issues).
  final pageTabs = <String, String>{};

  /// The scroll controller of the list on screen (for the scroll benchmark).
  ScrollController? debugActiveScroll;

  /// Remembers [q] for [viewKey].
  void setViewOptions(String viewKey, IssueQuery q) => viewOptions[viewKey] = q;

  /// The selected issue's ID. It survives reloads and snapshot replacements (PRD OB-4); views key rows by ID.
  String? selectedIssue;

  /// Selects [id] (null clears).
  void select(String? id) {
    selectedIssue = id;
    notifyListeners();
  }

  /// Replaces the snapshot (the watcher, TAI-042). The selection is kept while its issue exists.
  void replace(Workspace ws) {
    workspace = ws;
    if (search != null) searchSynced = search!.sync(ws);
    if (selectedIssue != null && ws.issue(selectedIssue!) == null) selectedIssue = null;
    notifyListeners();
  }
}
