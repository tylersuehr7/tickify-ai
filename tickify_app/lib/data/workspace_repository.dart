import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';
import 'package:tickify_core/tickify_core.dart' as core show apply;

import 'edit_results.dart';
import 'lint_runner.dart';
import 'note_history.dart';
import 'platform.dart';
import 'recent_workspaces.dart';
import 'search_index.dart';
import 'workspace_loader.dart';

/// The open workspace and every change made to it (TDP TD-10): the snapshot, loaded in a background isolate through
/// the cache (TD-12); edits applied through core `apply`, with undo and redo; lint results; and the search index.
/// Views listen and read slices. What the user has selected or scrolled to is not here: see `Nav`.
class WorkspaceRepository extends ChangeNotifier {
  /// Creates a repository. [supportDir] defaults to [appSupportDir] (tests pass a temp dir).
  WorkspaceRepository({String? supportDir}) : supportDir = supportDir ?? appSupportDir() {
    _lint = LintRunner(
      supportDir: this.supportDir,
      onProblems: (found) {
        problems = found;
        notifyListeners();
      },
    );
    recents = RecentWorkspaces(p.join(this.supportDir, 'prefs.json'));
  }

  /// Where caches and preferences live.
  final String supportDir;

  /// The folders opened before.
  late final RecentWorkspaces recents;

  late final LintRunner _lint;

  /// The open workspace's root, if any.
  String? root;

  /// Copies the full path on disk of the note at [path] (workspace-relative), and says so.
  Future<void> copyPath(String path) async {
    final r = root;
    if (r == null) return;
    await copyText(p.join(r, path));
    notice.value = const Notice('Copied the path');
  }

  /// The current snapshot.
  Workspace? workspace;

  /// How the last load went.
  LoadStats? lastLoad;

  /// Whether a load is running.
  bool loading = false;

  /// The last load error, if any.
  Object? error;

  /// The clock edits are stamped with (fixed in tests).
  Clock clock = Clock.system();

  /// Earlier versions of the open workspace's notes (kept in the support folder).
  NoteHistory? noteHistory;

  /// Whether the change being merged is this app's own edit (for [noteHistory]).
  var _merging = false;

  // ---------------------------------------------------------------------------------------------------------------
  // Opening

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
      if (root != r) noteHistory = NoteHistory(p.join(p.dirname(cache), 'history'));
      root = r;
      workspace = loaded.workspace;
      lastLoad = loaded.stats;
      if (search?.cachePath != cache) {
        unawaited(search?.close());
        search = SearchIndex(cache);
      }
      searchSynced = search!.sync(loaded.workspace);
      problems = null;
      _lint.schedule(r, now: clock.now, immediately: true);
      recents.remember(r, isWorkspace: loaded.workspace.info.format != null);
      unawaited(Future.microtask(createDueRecurring)); // after the open is announced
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

  /// Makes a new workspace in [folder] (created when missing; it may already hold notes) titled after its name, and
  /// opens it. A folder that is a workspace already is just opened. Returns why not, or null when it worked.
  Future<String?> createWorkspace(String folder) async {
    if (FileSystemEntity.typeSync(folder) == FileSystemEntityType.file) return '$folder is a file, not a folder';
    try {
      Directory(folder).createSync(recursive: true);
    } on FileSystemException catch (e) {
      return 'Could not make the folder: ${e.osError?.message ?? e.message}';
    }
    await open(folder);
    final ws = workspace;
    if (error != null || ws == null) return 'Could not open it: $error';
    if (ws.info.writable) return null;
    if (!ws.info.canInitialize) return ws.info.notWritableReason ?? 'This folder can\'t be made a workspace';
    final r = await apply(InitWorkspace(p.basename(root ?? folder)));
    if (r is! Applied) return r is Rejected ? r.problem.message : 'The folder changed meanwhile; try again';
    await reload();
    return null;
  }

  /// Closes the workspace: nothing is open and the next launch shows the Start view. Nothing of it is kept: no undo
  /// history, no problems, no pending conflict. The search index stays open, so reopening it is quick.
  void close() {
    if (root == null) return;
    _lint.cancel();
    root = null;
    workspace = null;
    lastLoad = null;
    error = null;
    problems = null;
    noteHistory = null;
    _gone.clear();
    _undo.clear();
    _redo.clear();
    notice.value = null;
    conflict.value = null;
    recents.clearLast();
    notifyListeners();
  }

  /// Saves [bytes] as a new attachment (F-4: an image, a PDF) named [name] in [folder] (workspace-relative), never
  /// over an existing file: `image.png`, then `image 1.png`… Written to a temp file first and renamed into place,
  /// so nothing ever sees half a file. Returns its workspace-relative path; null in a read-only workspace.
  Future<String?> addAttachment(String folder, String name, List<int> bytes) async {
    final r = root, ws = workspace;
    if (r == null || ws == null || !ws.info.writable) return null;
    final dir = Directory(p.join(r, folder))..createSync(recursive: true);
    final ext = p.extension(name),
        stem = p.basenameWithoutExtension(name).replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]]'), '-');
    var file = File(p.join(dir.path, '$stem$ext'));
    for (var k = 1; file.existsSync(); k++) {
      file = File(p.join(dir.path, '$stem $k$ext'));
    }
    final temp = File(p.join(dir.path, '.tickify-tmp-${DateTime.now().microsecondsSinceEpoch}$ext'));
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
    final rel = p.posix.joinAll(p.split(p.relative(file.path, from: r)));
    replace(ws.withText(rel, '')); // known at once (an attachment's text is never read), not after the watcher
    return rel;
  }

  /// Replaces the snapshot (the watcher, TAI-042) and keeps the search index and lint current.
  void replace(Workspace ws) {
    final before = workspace;
    if (before != null && !identical(before.notes, ws.notes)) _keepVersions(before, ws);
    workspace = ws;
    if (search != null) searchSynced = search!.sync(ws);
    if (root != null) _lint.schedule(root!, now: clock.now);
    notifyListeners();
  }

  /// Notes this app's own edit is moving (old path → new), while it is merged: their history went with them, so
  /// their old paths going away is not a change to keep.
  var _moving = const <String, String>{};

  /// Keeps the previous text of every note [after] changed (or removed) in [noteHistory]. A note renamed outside the
  /// app (the CLI, Obsidian, Finder) comes as one going and another coming, maybe in separate batches: when the one
  /// coming has the same text, or is the same issue (its `id`, or an old ID in its `aliases`), its history moves to
  /// the new path.
  void _keepVersions(Workspace before, Workspace after) {
    final history = noteHistory;
    if (history == null) return;
    final at = clock.now();
    for (final MapEntry(key: path, value: was) in before.notes.entries) {
      if (_moving.containsKey(path)) continue;
      final current = after.notes[path];
      if (identical(current, was) || current?.text == was.text) continue;
      history.record(path, was.text, at: at, mine: _merging);
      if (current == null && !_merging) _gone[path] = (hash: was.hash, id: _issueId(was), at: at);
    }
    _gone.removeWhere((_, g) => at.difference(g.at).abs() > _renameWindow);
    if (_merging || _gone.isEmpty) return;
    for (final MapEntry(key: path, value: note) in after.notes.entries) {
      if (before.notes.containsKey(path)) continue;
      // The same issue: its ID, or (moved to another team, F-12) an old ID in its aliases.
      final ids = {?_issueId(note), if (note.kind == NoteKind.issue) ...note.list('aliases')};
      final from = _gone.entries
          .where((g) => g.value.hash == note.hash || (g.value.id != null && ids.contains(g.value.id)))
          .map((g) => g.key)
          .firstOrNull;
      if (from == null) continue;
      _gone.remove(from);
      history.move(from, path);
    }
  }

  /// Notes that went away from outside the app lately, by path, to match with one arriving at another path (a rename
  /// whose delete and create the watcher brought separately).
  final _gone = <String, ({String hash, String? id, DateTime at})>{};

  /// How long a note that went away waits to be matched with one arriving.
  static const _renameWindow = Duration(seconds: 30);

  static String? _issueId(Note n) => n.kind == NoteKind.issue ? n.fields['id']?.value?.toString() : null;

  /// Puts back [version] (an earlier text of the note at [path], from [noteHistory]): its body is written over the
  /// current one, as one edit that undo takes back. The frontmatter stays as it is now (F-33).
  Future<ApplyResult> restoreVersion(String path, String version) async {
    final body = noteBodyText(parseNote(path, version));
    final r = await apply(WriteBody(path, body, baseHash: workspace?.notes[path]?.hash), announce: false);
    if (r is Applied) _say('Restored an earlier version');
    return r;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Lint and search

  /// Lint results for the workspace on disk (PRD LT-1), or null until the first run finishes.
  List<Problem>? problems;

  /// How long after the last change lint waits.
  set lintDelay(Duration d) => _lint.delay = d;

  /// Completes when the lint run that was pending at the time of the call is in.
  Future<void> get problemsReady => _lint.ready;

  /// Full-text search over the open workspace (UX-10), kept current on open and on every [replace].
  SearchIndex? search;

  /// Completes when the search index has caught up with the last [open] or [replace].
  Future<void> searchSynced = Future.value();

  @override
  void dispose() {
    _lint.dispose();
    recents.dispose();
    unawaited(search?.close());
    unawaited(_moves.close());
    super.dispose();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Editing (TDP TD-10, PRD FI-3, FI-6)

  /// Who the app's edits are made as: the lead (the first member) of the first team.
  String? get me => workspace?.teams.values.firstOrNull?.lead ?? userName ?? _systemUser;

  /// Who edits are made as when the workspace has no team to say (the first team's lead is then this person); the
  /// system user when null.
  String? userName;

  /// Who edits are made as in a workspace that has no team yet (so the first team can be created): the system user.
  static String? get _systemUser {
    final u = Platform.environment['TICKIFY_USER'] ?? Platform.environment['USER'];
    return u == null || u.isEmpty ? null : '${u[0].toUpperCase()}${u.substring(1)}';
  }

  final _undo = <_Step>[];
  final _redo = <_Step>[];

  /// Whether [undo] has something to undo.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether [redo] has something to redo.
  bool get canRedo => _redo.isNotEmpty;

  /// The last result worth telling: an applied edit, an undo, a refusal. The shell shows it for a few seconds.
  final notice = ValueNotifier<Notice?>(null);

  final _moves = StreamController<Map<String, String>>.broadcast(sync: true);

  /// Notes an applied edit, undo or redo moved, old path to new (a renamed document, the notes of a moved folder),
  /// so what points at them (the open page, back and forward) can follow.
  Stream<Map<String, String>> get moves => _moves.stream;

  /// A same-key conflict waiting for a choice (PRD FI-3): the shell shows both values.
  final conflict = ValueNotifier<PendingConflict?>(null);

  /// Applies [edit] as [me] through core `apply` (base hashes, re-plan on stale, the workspace lock), updates the
  /// snapshot without waiting for the watcher, and remembers the inverse for [undo]. Refusals and conflicts come back
  /// to the caller and as a [notice]; nothing is written for them.
  ///
  /// [history] false keeps the edit off the undo stack and [announce] false keeps it out of the toast: for autosaves
  /// (the document editor has its own "Saved" and its own undo).
  Future<ApplyResult> apply(Edit edit, {bool history = true, bool announce = true}) async {
    final ws = workspace, r = root, actor = me;
    if (ws == null || r == null) throw StateError('no workspace open');
    // A read-only folder takes one edit: the one that makes it a workspace.
    if ((!ws.info.writable && edit is! InitWorkspace) || actor == null) {
      return _refuse(Problem('not-writable', ws.info.notWritableReason ?? 'this workspace has no team lead', path: ''));
    }
    final result = await core.apply(LocalFs(r), ws, edit, Human(actor), clock: clock);
    switch (result) {
      case Applied(:final plan):
        _merge(result);
        if (history) {
          _undo.add(_Step(plan.inverse, _written(plan), describeEdit(edit), editSubjects(edit)));
          _redo.clear();
        }
        if (announce) _say(describeEdit(edit));
      case Rejected(:final problem):
        _refuse(problem);
      case Conflict():
        conflict.value = PendingConflict(result, edit);
    }
    return result;
  }

  /// Resolves [conflict]: keeping mine re-applies the edit on the file as it is now (other keys' changes stay);
  /// keeping theirs leaves the file as the other writer left it. Either way the snapshot re-reads the file first.
  Future<ApplyResult?> resolveConflict({required bool keepMine}) async {
    final pending = conflict.value, r = root;
    if (pending == null || r == null) return null;
    conflict.value = null;
    final path = pending.conflict.path;
    replace(workspace!.withText(path, await LocalFs(r).read(path)));
    if (keepMine) return apply(pending.edit);
    _say('Kept theirs: ${pending.conflict.key} is ${showValue(pending.conflict.theirs)}');
    return null;
  }

  /// Makes the issues recurring templates are due to make (F-38), one per template, and says what it made. Not on
  /// the undo stack: ⌘Z takes back what you did, not what the schedule did. Nothing in a read-only workspace; a
  /// template another tool ran meanwhile is skipped. Returns the new issues' IDs.
  Future<List<String>> createDueRecurring() async {
    final ws = workspace;
    if (ws == null || root == null || !ws.info.writable || me == null) return const [];
    final made = <String>[];
    for (final (:recurring, :day) in dueRecurring(ws, clock.now())) {
      final r = await apply(CreateRecurringIssue(recurring.path, isoDay(day)), history: false, announce: false);
      if (r is Applied) {
        final path = r.plan.changes.whereType<Create>().first.path;
        made.add(r.workspace.notes[path]?.string('id') ?? path);
      }
    }
    if (made.length == 1) {
      final i = workspace?.issue(made.single);
      _say('Recurring: made ${made.single}${i == null ? '' : ' ${i.title}'}');
    } else if (made.isNotEmpty) {
      _say('Recurring: made ${made.length} issues (${made.join(', ')})');
    }
    return made;
  }

  /// Whether the next [undo] (or [redo]) is about the note at [path] and leaves a note there: its status, a new
  /// version of it, or any change to it alone. On that note's own page, ⌘Z may take it back.
  bool stepIsAbout(String path, {bool redo = false}) {
    final stack = redo ? _redo : _undo;
    if (stack.isEmpty) return false;
    final changes = stack.last.inverse.changes;
    return stack.last.subjects.contains(path) ||
        (changes.isNotEmpty && changes.every((c) => c is Patch && c.path == path));
  }

  /// Whether the next [undo] (or [redo]) would delete the note at [path]: undo its creation, or move it (or a folder
  /// holding it) to the trash. A rename or move elsewhere is not a delete; the page showing it follows it. Nor is
  /// replacing it: undoing a new version deletes it and moves the one before back to its path.
  bool stepDeletes(String path, {bool redo = false}) {
    final stack = redo ? _redo : _undo;
    if (stack.isEmpty) return false;
    bool inside(String folder) => path.startsWith('$folder/');
    final changes = stack.last.inverse.changes;
    if (changes.any((c) => (c is Move || c is Create) && c.path == path)) return false;
    return changes.any(
      (c) => switch (c) {
        Delete(path: final p) => p == path,
        Move(:final from, path: final to) => from == path && isExcludedPath(to),
        RemoveFolder(path: final p) => inside(p),
        MoveFolder(:final from, path: final to) => inside(from) && isExcludedPath(to),
        _ => false,
      },
    );
  }

  /// Undoes the last edit (Cmd+Z). A file changed since is merged, or the undo is refused and stays on the stack.
  /// Null when there is nothing to undo.
  Future<ApplyResult?> undo() => _step(_undo, _redo, 'Undid');

  /// Redoes the last undone edit (Cmd+Shift+Z), with the same merging as [undo].
  Future<ApplyResult?> redo() => _step(_redo, _undo, 'Redid');

  Future<ApplyResult?> _step(List<_Step> from, List<_Step> to, String verb) async {
    final r = root, actor = me;
    if (from.isEmpty || r == null || actor == null) return null;
    final s = from.removeLast();
    final fs = LocalFs(r);
    // The snapshot can lag the disk by one watcher batch: read what the undo touches first.
    var ws = workspace!;
    for (final path in _paths(s.inverse.changes)) {
      // `.trash/` (where deletes go) is never part of the workspace (F-4, F-37).
      ws = ws.withText(path, isExcludedPath(path) ? null : await fs.read(path));
    }
    final planned = planUndo(ws, s.inverse, s.written, clock);
    if (planned is Rejected) {
      from.add(s);
      return _refuse(planned.problem);
    }
    final result = await core.apply(
      fs,
      ws,
      RestoreFiles((planned as Planned).plan.changes),
      Human(actor),
      clock: clock,
    );
    if (result case Applied(:final plan)) {
      _merge(result);
      to.add(_Step(plan.inverse, _written(plan), s.label, s.subjects));
      _say('$verb: ${s.label}');
    } else {
      from.add(s);
      if (result case Rejected(:final problem)) _refuse(problem);
    }
    return result;
  }

  /// Puts the files [result] wrote into the current snapshot (which the watcher may have moved on meanwhile): each
  /// file it touched, every file of a folder it moved (at the old path and the new), and its folders.
  void _merge(Applied result) {
    var ws = workspace!;
    final after = result.workspace;
    final paths = {..._paths(result.plan.changes)};
    for (final c in result.plan.changes.whereType<MoveFolder>()) {
      for (final path in [...ws.notes.keys, ...ws.otherPaths, ...after.notes.keys, ...after.otherPaths]) {
        if (path.startsWith('${c.from}/') || path.startsWith('${c.path}/')) paths.add(path);
      }
    }
    for (final path in paths) {
      final text = path.endsWith('.md')
          ? after.notes[path]?.text
          : (after.otherPaths.contains(path) ? after.boards[path] ?? '' : null);
      ws = ws.withText(path, text);
    }
    if (result.plan.changes.any((c) => c is MakeFolder || c is RemoveFolder || c is MoveFolder)) {
      ws = ws.withFolders(after.folders);
    }
    // A note renamed or moved (a folder's too) takes its history with it.
    final moving = <String, String>{
      for (final c in result.plan.changes)
        if (c case Move(:final from, :final path) when from.endsWith('.md')) from: path,
      for (final c in result.plan.changes.whereType<MoveFolder>())
        for (final note in workspace!.notes.keys)
          if (note.startsWith('${c.from}/')) note: '${c.path}${note.substring(c.from.length)}',
    };
    moving.forEach((from, to) => noteHistory?.move(from, to));
    _moving = moving;
    _merging = true;
    try {
      replace(ws);
    } finally {
      _merging = false;
      _moving = const {};
    }
    if (moving.isNotEmpty && !_moves.isClosed) _moves.add(moving);
  }

  static Iterable<String> _paths(List<FileChange> changes) => {
    for (final c in changes) ...(c is Move ? [c.from, c.path] : [c.path]),
  };

  static Map<String, String> _written(Plan plan) => {
    for (final c in plan.changes)
      if (c case Patch(:final path, :final text) || Create(:final path, :final text)) path: text,
  };

  Rejected _refuse(Problem problem) {
    _say(problem.message, error: true);
    return Rejected(problem);
  }

  void _say(String text, {bool error = false}) => notice.value = Notice(text, error: error);
}

/// One undo (or redo) step: how to put the files back, what the step wrote, and what it was.
class _Step {
  const _Step(this.inverse, this.written, this.label, [this.subjects = const {}]);
  final RestoreFiles inverse;
  final Map<String, String> written;
  final String label;
  final Set<String> subjects; // the notes it is about, which stay where they are (editSubjects)
}

/// A [Conflict] and the edit that ran into it.
class PendingConflict {
  /// Creates the pending conflict.
  const PendingConflict(this.conflict, this.edit);

  /// Which key, both values.
  final Conflict conflict;

  /// What I asked for (re-applied on Keep mine).
  final Edit edit;
}

/// Something to tell after an edit.
class Notice {
  /// Creates a notice.
  const Notice(this.text, {this.error = false});

  /// What happened.
  final String text;

  /// Whether it is a refusal or failure.
  final bool error;
}
