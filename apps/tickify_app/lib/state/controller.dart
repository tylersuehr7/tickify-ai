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
      problems = null;
      _scheduleLint(Duration.zero);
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

  /// Lint results for the workspace on disk (PRD LT-1), or null until the first run finishes. Runs in a background
  /// isolate after [open] and [lintDelay] after the last [replace]; a result older than a newer run is dropped.
  List<Problem>? problems;

  /// How long after the last change lint waits (a burst of agent writes lints once).
  Duration lintDelay = const Duration(milliseconds: 300);

  /// Completes when the lint run that was pending at the time of the call is in.
  Future<void> get problemsReady => _lintDone?.future ?? Future.value();

  Timer? _lintTimer;
  var _lintSeq = 0;
  Completer<void>? _lintDone;

  void _scheduleLint(Duration delay) {
    final r = root;
    if (r == null) return;
    _lintTimer?.cancel();
    if (_lintDone == null || _lintDone!.isCompleted) _lintDone = Completer<void>();
    final done = _lintDone!;
    _lintTimer = Timer(delay, () async {
      final seq = ++_lintSeq;
      final cache = cachePathFor(r, baseDir: supportDir);
      final now = DateTime.now();
      try {
        final result = await _lintInIsolate(r, cache, now);
        if (seq == _lintSeq && root == r) {
          problems = result;
          notifyListeners();
        }
      } on Object catch (e) {
        if (Directory(r).existsSync()) debugPrint('lint failed: $e');
      }
      if (seq == _lintSeq && !done.isCompleted) done.complete();
    });
  }

  // Static, so the isolate closure captures only its arguments (not the controller's completers).
  static Future<List<Problem>> _lintInIsolate(String root, String cache, DateTime now) =>
      Isolate.run(() => lintFromDisk(root, cache, now));

  @override
  void dispose() {
    _lintTimer?.cancel();
    unawaited(search?.close());
    super.dispose();
  }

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
    _scheduleLint(lintDelay);
    if (selectedIssue != null && ws.issue(selectedIssue!) == null) selectedIssue = null;
    notifyListeners();
  }
}
