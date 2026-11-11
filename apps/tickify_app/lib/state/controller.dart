import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';
import 'package:tickify_core/tickify_core.dart' as core show apply;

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
      final r = _prefs()['lastWorkspace'] as String?;
      return r != null && Directory(r).existsSync() ? r : null;
    } on Object {
      return null;
    }
  }

  Map<String, Object?> _prefs() {
    try {
      return jsonDecode(File(_prefsPath).readAsStringSync()) as Map<String, Object?>;
    } on Object {
      return {};
    }
  }

  /// Workspaces opened before, latest first, that still exist (at most [recentLimit]). Only real workspaces are
  /// kept: a folder that was opened but never made one is not.
  List<String> recentRoots() => [
    for (final r in (_prefs()['recent'] as List?)?.whereType<String>() ?? const <String>[])
      if (Directory(r).existsSync()) r,
  ];

  /// How many [recentRoots] are kept.
  static const recentLimit = 6;

  /// Remembers [r] as the last folder, and as the latest recent one when it is a workspace.
  void _remember(String r, {required bool workspace}) {
    final prefs = _prefs();
    final recent = [
      if (workspace) r,
      for (final x in (prefs['recent'] as List?)?.whereType<String>() ?? const <String>[])
        if (x != r || !workspace) x,
    ].take(recentLimit).toList();
    Directory(supportDir).createSync(recursive: true);
    File(_prefsPath).writeAsStringSync(jsonEncode({...prefs, 'lastWorkspace': r, 'recent': recent}));
  }

  /// Drops [r] from [recentRoots].
  void forgetRecent(String r) {
    final prefs = _prefs();
    final recent = [
      for (final x in (prefs['recent'] as List?)?.whereType<String>() ?? const <String>[])
        if (x != r) x,
    ];
    File(_prefsPath).writeAsStringSync(jsonEncode({...prefs, 'recent': recent}));
    notifyListeners();
  }

  /// Makes a new workspace in [folder] (created when missing; it may already hold notes) titled after its name, and
  /// opens it. A folder that is a workspace already is just opened. Returns why not, or null when it worked.
  Future<String?> createWorkspace(String folder) async {
    final dir = Directory(folder);
    if (FileSystemEntity.typeSync(folder) == FileSystemEntityType.file) return '$folder is a file, not a folder';
    try {
      dir.createSync(recursive: true);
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
      _remember(r, workspace: loaded.workspace.info.format != null);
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
      final now = clock.now();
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

  /// Issues picked with X, Shift+X, Shift+click or Cmd+A (PRD UX-9); pickers then edit all of them as one step.
  final selection = <String>{};
  String? _anchor;

  /// Toggles [id] in [selection] and makes it the anchor for ranges.
  void toggleSelected(String id) {
    if (!selection.remove(id)) selection.add(id);
    _anchor = id;
    notifyListeners();
  }

  /// Selects from the anchor (or the cursor) to [to] in [ids], the view's order.
  void selectRange(List<String> ids, String to) {
    final from = ids.indexOf(_anchor ?? selectedIssue ?? to), end = ids.indexOf(to);
    if (end < 0) return;
    final a = from < 0 ? end : from;
    selection.addAll(ids.sublist(a < end ? a : end, (a < end ? end : a) + 1));
    _anchor ??= to;
    notifyListeners();
  }

  /// Selects every issue in [ids].
  void selectAll(List<String> ids) {
    selection.addAll(ids);
    notifyListeners();
  }

  /// Empties [selection].
  void clearSelection() {
    if (selection.isEmpty) return;
    selection.clear();
    _anchor = null;
    notifyListeners();
  }

  /// Replaces the snapshot (the watcher, TAI-042). The selection is kept while its issue exists.
  void replace(Workspace ws) {
    workspace = ws;
    selection.removeWhere((id) => ws.issue(id) == null);
    if (search != null) searchSynced = search!.sync(ws);
    _scheduleLint(lintDelay);
    if (selectedIssue != null && ws.issue(selectedIssue!) == null) selectedIssue = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Editing (TDP TD-10, PRD FI-3, FI-6).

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

  /// The clock edits are stamped with (fixed in tests).
  Clock clock = Clock.system();

  final _undo = <_Step>[];
  final _redo = <_Step>[];

  /// Whether [undo] has something to undo.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether [redo] has something to redo.
  bool get canRedo => _redo.isNotEmpty;

  /// The last result worth telling: an applied edit, an undo, a refusal. The shell shows it for a few seconds.
  final notice = ValueNotifier<Notice?>(null);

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
          _undo.add(_Step(plan.inverse, _written(plan), describeEdit(edit)));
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

  /// The issue whose title is being edited inline (E), if any.
  final editingTitle = ValueNotifier<String?>(null);

  /// A same-key conflict waiting for a choice (PRD FI-3): the shell shows both values.
  final conflict = ValueNotifier<PendingConflict?>(null);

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
      ws = ws.withText(path, await fs.read(path));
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
      to.add(_Step(plan.inverse, _written(plan), s.label));
      _say('$verb: ${s.label}');
    } else {
      from.add(s);
      if (result case Rejected(:final problem)) _refuse(problem);
    }
    return result;
  }

  /// Puts the files [result] wrote into the current snapshot (which the watcher may have moved on meanwhile).
  void _merge(Applied result) {
    var ws = workspace!;
    for (final path in _paths(result.plan.changes)) {
      ws = ws.withText(path, result.workspace.notes[path]?.text);
    }
    replace(ws);
  }

  static Iterable<String> _paths(List<FileChange> changes) => {
    for (final c in changes) ...(c is Move ? [c.from, c.path] : [c.path]),
  };

  static Map<String, String> _written(Plan p) => {
    for (final c in p.changes)
      if (c case Patch(:final path, :final text) || Create(:final path, :final text)) path: text,
  };

  Rejected _refuse(Problem p) {
    _say(p.message, error: true);
    return Rejected(p);
  }

  void _say(String text, {bool error = false}) => notice.value = Notice(text, error: error);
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

/// A frontmatter value as shown to a person: lists joined, null as "empty".
String showValue(Object? v) => switch (v) {
  null => 'empty',
  final List<Object?> l => l.isEmpty ? 'empty' : l.join(', '),
  final bool b => b ? 'checked' : 'unchecked',
  _ => '$v',
};

/// Something to tell after an edit.
class Notice {
  /// Creates a notice.
  const Notice(this.text, {this.error = false});

  /// What happened.
  final String text;

  /// Whether it is a refusal or failure.
  final bool error;
}

class _Step {
  const _Step(this.inverse, this.written, this.label);
  final RestoreFiles inverse;
  final Map<String, String> written;
  final String label;
}

/// A short description of [edit] for notices and the undo menu ("status of ORB-007 → In Review").
String describeEdit(Edit edit) => switch (edit) {
  SetProperty(:final issue, :final key, :final value) =>
    '$key of $issue → ${value is List ? value.join(', ') : value ?? 'empty'}',
  AddToList(:final issue, :final key, :final item) => '$item added to $key of $issue',
  RemoveFromList(:final issue, :final key, :final item) => '$item removed from $key of $issue',
  SetTitle(:final issue, :final title) => '$issue renamed to $title',
  ToggleCriterion(:final issue, :final index, :final checked) =>
    '${checked ? 'Checked' : 'Unchecked'} criterion ${index + 1} of $issue',
  AddCriterion(:final issue) => 'Criterion added to $issue',
  AppendLog(:final issue) => 'Log line added to $issue',
  CreateIssue(:final team, :final title) => 'Created "$title" in $team',
  CreateTeam(:final name) => 'Created team $name',
  CreateProject(:final title) => 'Created project $title',
  CreateDocument(:final title) => 'Created document $title',
  WriteBody(:final path) => 'Edited ${path.split('/').last}',
  SetProjectProperty(:final project, :final key, :final value) =>
    '${key == 'target_date' ? 'Target date' : 'Status'} of $project → ${value ?? 'none'}',
  SetMilestoneProperty(:final project, :final milestone, :final key, :final value) =>
    '${key == 'target_date' ? 'Target date' : 'Status'} of $milestone ($project) → ${value ?? 'none'}',
  CreateMilestone(:final name) => 'Created milestone $name',
  RenameMilestone(:final milestone, :final name) => '$milestone renamed to $name',
  SetTeamList(:final team, :final key) => 'Updated the ${key == 'statuses' ? 'statuses' : 'labels'} of $team',
  InitWorkspace() => 'This folder is now a TickifyAI workspace',
  CreateTemplate(:final kind, :final name) =>
    kind == 'project' ? 'Project template customized' : 'Created template $name',
  DeleteTemplate(:final path) => 'Removed template ${path.split('/').last.replaceAll('.md', '')}',
  RenameTemplate(:final name) => 'Template renamed to $name',
  MoveIssue(:final issue) => '$issue moved',
  ClaimIssue(:final issue) => '$issue claimed',
  ReleaseIssue(:final issue) => '$issue released',
  Batch(:final edits) => '${edits.length} changes',
  _ => 'Edit',
};
