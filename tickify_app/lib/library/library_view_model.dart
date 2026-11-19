import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'library_rules.dart';

/// A Library's state (the workspace's, a team's or a project's): which folders are open (remembered for the session
/// in [Nav.memory]), the document or folder being named or renamed, and the edits each makes. Deletes go to the trash
/// and undo with ⌘Z.
class LibraryViewModel extends ChangeNotifier {
  /// Creates the model, for the workspace's Library or, with [team], that team's, or with [project], that project's.
  LibraryViewModel({required this.repository, required this.nav, this.team, this.project});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The team whose Library this is (its key); null for the workspace's or a project's.
  final String? team;

  /// The project whose Library this is (its ID); null for the workspace's or a team's.
  final String? project;

  Project? get _project => project == null ? null : repository.workspace?.project(project!);
  Team? get _team => team == null ? null : repository.workspace?.team(team!);

  /// The Library's folder: `_Library`, `<Team>/_Library`, or `<project>/_Library`.
  String get root {
    if (_project case final p?) return projectLibrary(p);
    if (_team case final t?) return teamLibrary(t);
    return libraryFolder;
  }

  /// How many of the team's or project's documents are still in its `Resources/`, where they were kept before it had
  /// a Library (format/v1.md F-37): shown so they can be moved in.
  int get documentsInResources {
    final ws = repository.workspace, folder = _project?.folder ?? _team?.folder;
    if (ws == null || folder == null) return 0;
    return ws.notes.keys.where((p) => p.startsWith('$folder/Resources/')).length;
  }

  /// Whether the team (a project's: its team) has document templates to start one from (its
  /// `Templates/Documents/`); never for the workspace's Library.
  bool get hasTemplates {
    final ws = repository.workspace, key = _project?.teamKey ?? team;
    return ws != null && key != null && documentTemplates(ws, key).isNotEmpty;
  }

  /// Why moving them in was refused, if it was.
  String? resourcesError;

  /// Moves everything in the team's or project's `Resources/` into its Library (⌘Z undoes).
  Future<void> moveResourcesIn() async {
    final owner = project ?? team;
    if (owner == null) return;
    final r = await repository.apply(MoveResourcesToLibrary(owner));
    resourcesError = switch (r) {
      Applied() => null,
      Rejected(:final problem) => problem.message,
      _ => 'The files changed meanwhile; try again',
    };
    notifyListeners();
  }

  /// The new document or folder being named, if any.
  LibraryDraft? draft;

  /// The document or folder being renamed, if any.
  String? renaming;

  /// Why the last name was refused (shown under the field).
  String? error;

  Set<String> get _open => nav.memory.openLibraryFolders;

  /// Whether the workspace can be written.
  bool get writable => repository.workspace?.info.writable ?? false;

  /// The Library.
  LibraryEntry get tree {
    final ws = repository.workspace;
    return ws == null ? LibraryEntry(root, root, folder: true) : libraryTree(ws, root: root);
  }

  /// The rows on screen.
  List<LibraryRow> get rows => libraryRows(tree, _open, draft: draft);

  /// Opens or closes [folder].
  void toggle(String folder) {
    if (!_open.remove(folder)) _open.add(folder);
    notifyListeners();
  }

  /// Starts naming a new document (or, with [folder], a folder) in [parent].
  void startNew(String parent, {required bool folder}) {
    draft = LibraryDraft(parent, folder: folder);
    renaming = null;
    error = null;
    if (parent != root) _open.add(parent);
    notifyListeners();
  }

  /// Starts renaming the document or folder at [path].
  void startRename(String path) {
    renaming = path;
    draft = null;
    error = null;
    notifyListeners();
  }

  /// Stops naming or renaming.
  void cancel() {
    if (draft == null && renaming == null && error == null) return;
    draft = null;
    renaming = null;
    error = null;
    notifyListeners();
  }

  /// Makes the draft, or renames, with [name]. A new document opens to write in. A blank name cancels. False when
  /// the name was refused (the field stays, with [error]).
  Future<bool> commit(String name) async {
    if (name.trim().isEmpty) {
      cancel();
      return true;
    }
    final d = draft, from = renaming;
    final Edit edit;
    if (d != null) {
      edit = d.folder ? CreateFolder(d.parent, name) : CreateDocument(d.parent, name);
    } else if (from != null) {
      final isFolder = !from.endsWith('.md');
      edit = isFolder ? RenameFolder(from, name) : RenameDocument(from, name);
    } else {
      return true;
    }
    final r = await repository.apply(edit);
    if (r is! Applied) {
      error = r is Rejected ? r.problem.message : 'The files changed meanwhile; try again';
      notifyListeners();
      return false;
    }
    final made = r.plan.changes;
    draft = null;
    renaming = null;
    error = null;
    if (from != null && !from.endsWith('.md')) {
      // A renamed folder that was open stays open.
      final to = made.whereType<MoveFolder>().firstOrNull?.path;
      if (to != null) nav.memory.openLibraryFolders = renamedOpen(_open, from, to);
    }
    if (d != null && !d.folder) {
      final created = made.whereType<Create>().firstOrNull?.path;
      if (created != null) nav.go(DocTarget(created));
    } else if (d != null) {
      final folder = made.whereType<MakeFolder>().firstOrNull?.path;
      if (folder != null) _open.add(folder);
    }
    notifyListeners();
    return true;
  }

  /// Moves the document or folder at [path] to the trash (⌘Z puts it back).
  Future<void> delete(String path) async {
    if (renaming == path) renaming = null;
    await repository.apply(path.endsWith('.md') ? DeleteDocument(path) : DeleteFolder(path));
    notifyListeners();
  }

  /// Moves the document or folder at [path] into [folder] (dropped there), which opens to show it. What was open
  /// inside a moved folder stays open.
  Future<void> move(String path, String folder) async {
    if (!canMoveInto(path, folder)) return;
    final r = await repository.apply(MoveToFolder(path, folder));
    if (r is Applied) {
      final to = '$folder/${path.split('/').last}';
      if (!path.endsWith('.md')) nav.memory.openLibraryFolders = renamedOpen(_open, path, to);
      if (folder != root) _open.add(folder);
    }
    notifyListeners();
  }

  /// Opens the document at [path].
  void open(String path) => nav.go(DocTarget(path));
}
