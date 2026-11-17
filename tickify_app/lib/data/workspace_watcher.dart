import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import 'workspace_repository.dart';

/// Keeps the repository's snapshot in step with the files (TDP TD-11, PRD OB-4): FSEvents batched for 10 ms (FSEvents already coalesces), only
/// files whose content hash changed are re-read; more than 200 events in a batch (or a folder event) reloads
/// everything through the cache; a reconcile pass (mtime and size of every file) catches missed events (R-3).
class WorkspaceWatcher {
  /// Watches [repository]'s workspace.
  WorkspaceWatcher(this.repository, {this.batch = const Duration(milliseconds: 10), this.rescanAbove = 200});

  /// The state to update.
  final WorkspaceRepository repository;

  /// How long events are collected before they are applied.
  final Duration batch;

  /// Batches larger than this reload everything.
  final int rescanAbove;

  StreamSubscription<FileSystemEvent>? _sub;
  Timer? _timer, _reconcileTimer;
  final _pending = <String>{};
  var _folderEvent = false;
  Map<String, (int, int)> _stats = {};

  /// When the last batch was applied, and how many files it changed (for tests and the budget harness).
  final applied = StreamController<int>.broadcast();

  /// Starts watching; [reconcileEvery] also schedules the periodic reconcile pass.
  void start({Duration? reconcileEvery = const Duration(seconds: 30)}) {
    final root = repository.root!;
    _stats = _statAll(root);
    _sub = Directory(root).watch(recursive: true).listen(_onEvent);
    if (reconcileEvery != null) _reconcileTimer = Timer.periodic(reconcileEvery, (_) => reconcile());
  }

  /// Stops watching.
  Future<void> stop() async {
    await _sub?.cancel();
    _timer?.cancel();
    _reconcileTimer?.cancel();
    await applied.close();
  }

  void _onEvent(FileSystemEvent e) {
    final root = repository.root;
    if (root == null) return;
    for (final path in [e.path, if (e is FileSystemMoveEvent && e.destination != null) e.destination!]) {
      if (!p.isWithin(root, path)) continue;
      final rel = p.posix.joinAll(p.split(p.relative(path, from: root)));
      final folder = rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
      // Atomic saves (TickifyAI's own, Obsidian's, most editors') write a temp file and rename it over the target.
      // On macOS the rename is reported only by the temp file's path (no destination), so the folder is compared.
      if (isExcludedPath(rel) || (e is FileSystemMoveEvent && e.destination == null)) {
        if (!folder.split('/').any((s) => s.startsWith('.'))) _dirtyFolders.add(folder);
        if (isExcludedPath(rel)) continue;
      }
      if (e.isDirectory) _folderEvent = true;
      _pending.add(rel);
    }
    _timer ??= Timer(batch, _flush);
  }

  final _dirtyFolders = <String>{};

  /// Files in [folders] whose mtime or size differ from what's known, plus files that appeared or vanished there.
  Set<String> _changedIn(Set<String> folders) {
    final root = repository.root!;
    final out = <String>{};
    for (final folder in folders) {
      final d = Directory(folder.isEmpty ? root : p.join(root, folder));
      final seen = <String>{};
      if (d.existsSync()) {
        for (final e in d.listSync(followLinks: false).whereType<File>()) {
          final name = p.basename(e.path);
          if (name.startsWith('.')) continue;
          final rel = folder.isEmpty ? name : '$folder/$name';
          seen.add(rel);
          final st = e.statSync();
          if (_stats[rel] != (st.modified.microsecondsSinceEpoch, st.size)) out.add(rel);
        }
      }
      for (final known in _stats.keys) {
        final kf = known.contains('/') ? known.substring(0, known.lastIndexOf('/')) : '';
        if (kf == folder && !seen.contains(known)) out.add(known);
      }
    }
    return out;
  }

  Future<void> _flush() async {
    _timer = null;
    if (repository.root == null) return; // closed meanwhile
    final paths = {..._pending, ..._changedIn(_dirtyFolders)};
    _pending.clear();
    _dirtyFolders.clear();
    final folder = _folderEvent;
    _folderEvent = false;
    if (folder || paths.length > rescanAbove) {
      await repository.reload();
      if (repository.root case final root?) _stats = _statAll(root);
      if (!applied.isClosed) applied.add(paths.length);
      return;
    }
    _applyPaths(paths);
  }

  /// Re-reads [paths] and applies those whose content changed; returns how many did.
  int _applyPaths(Iterable<String> paths) {
    final start = repository.workspace;
    final root = repository.root;
    if (start == null || root == null) return 0;
    var ws = start;
    var changed = 0;
    for (final rel in paths) {
      final f = File(p.join(root, rel));
      final exists = f.existsSync();
      if (isBoardPath(rel)) {
        // A board's text is kept (F-32), so a change to it counts, not only its coming and going.
        final text = exists ? f.readAsStringSync() : null;
        if (text != ws.boards[rel] || exists != ws.otherPaths.contains(rel)) {
          ws = ws.withText(rel, text);
          changed++;
        }
        continue;
      }
      if (!rel.endsWith('.md')) {
        final known = ws.otherPaths.contains(rel);
        if (exists != known) {
          ws = ws.withText(rel, exists ? '' : null);
          changed++;
        }
        continue;
      }
      final text = exists ? f.readAsStringSync() : null;
      final current = ws.notes[rel];
      if (text == null && current == null) continue;
      if (text != null && current != null && hashText(text) == current.hash) continue; // unchanged (e.g. our own write)
      ws = ws.withText(rel, text);
      changed++;
      if (exists) {
        final st = f.statSync();
        _stats[rel] = (st.modified.microsecondsSinceEpoch, st.size);
      } else {
        _stats.remove(rel);
      }
    }
    if (changed > 0) repository.replace(ws);
    if (!applied.isClosed) applied.add(changed);
    return changed;
  }

  /// Compares every file's mtime and size with what's known and applies the differences (on window focus, every
  /// 30 s). Returns how many files changed.
  int reconcile() {
    final root = repository.root;
    if (root == null) return 0;
    final now = _statAll(root);
    final diff = <String>{
      for (final e in now.entries)
        if (_stats[e.key] != e.value) e.key,
      for (final k in _stats.keys)
        if (!now.containsKey(k)) k,
    };
    _stats = now;
    return diff.isEmpty ? 0 : _applyPaths(diff);
  }

  static Map<String, (int, int)> _statAll(String root) {
    final out = <String, (int, int)>{};
    final prefix = root.length + 1;
    void walk(Directory d) {
      for (final e in d.listSync(followLinks: false)) {
        if (p.basename(e.path).startsWith('.')) continue;
        if (e is Directory) {
          walk(e);
        } else if (e is File) {
          final st = e.statSync();
          out[e.path.substring(prefix)] = (st.modified.microsecondsSinceEpoch, st.size);
        }
      }
    }

    walk(Directory(root));
    return out;
  }
}

/// Keeps a [WorkspaceWatcher] on whichever workspace [repository] has open: one starts when a workspace opens, moves
/// when another one opens, and stops when it closes.
class OpenWorkspaceWatcher {
  /// Starts following [repository].
  OpenWorkspaceWatcher(this.repository, {this.reconcileEvery = const Duration(seconds: 30)}) {
    repository.addListener(_follow);
    _follow();
  }

  /// The workspace to follow.
  final WorkspaceRepository repository;

  /// How often each watcher runs its reconcile pass (null: never, for tests).
  final Duration? reconcileEvery;

  WorkspaceWatcher? _watcher;
  String? _root;

  /// The watcher on the open workspace; null when none is open.
  WorkspaceWatcher? get watcher => _watcher;

  void _follow() {
    final root = repository.root;
    if (root == _root) return;
    unawaited(_watcher?.stop());
    _root = root;
    _watcher = root == null ? null : (WorkspaceWatcher(repository)..start(reconcileEvery: reconcileEvery));
  }

  /// Stops following and watching.
  Future<void> dispose() async {
    repository.removeListener(_follow);
    await _watcher?.stop();
  }
}
