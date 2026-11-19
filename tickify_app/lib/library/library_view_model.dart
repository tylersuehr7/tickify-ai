import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'library_rules.dart';

/// A Library's state: the combined one (every library: the workspace's, each pod's, each project's, as sections) or,
/// with a pod or a project, that one's alone. Which folders and sections are open (remembered for the session in
/// [Nav.memory]), the row the keyboard is on, the document or folder being named or renamed, and the edits each
/// makes. Deletes go to the trash and undo with ⌘Z.
class LibraryViewModel extends ChangeNotifier {
  /// Creates the model: the combined Library or, with [pod], that pod's, or with [project], that project's.
  LibraryViewModel({required this.repository, required this.nav, this.pod, this.project});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The pod whose Library this is (its key); null for the combined one or a project's.
  final String? pod;

  /// The project whose Library this is (its ID); null for the combined one or a pod's.
  final String? project;

  /// Whether this is the combined Library: every library with something in it, each a section under its heading.
  bool get combined => pod == null && project == null;

  Project? get _project => project == null ? null : repository.workspace?.project(project!);
  Pod? get _pod => pod == null ? null : repository.workspace?.pod(pod!);

  /// The Library's folder: a pod's or a project's; the workspace's for the combined one (its first section).
  String get root {
    if (_project case final p?) return projectLibrary(p);
    if (_pod case final t?) return podLibrary(t);
    return libraryFolder;
  }

  Workspace? _sectionsOf; // the workspace [_sections] was made from
  var _sections = const <LibrarySection>[];

  /// The libraries shown: every one in the combined Library, else the one.
  List<LibrarySection> get sections {
    final ws = repository.workspace;
    if (ws == null) return const [];
    if (!identical(ws, _sectionsOf) || (!combined && _sections.firstOrNull?.root != root)) {
      _sectionsOf = ws;
      final all = combined ? librarySections(ws) : const <LibrarySection>[];
      _hasPodSections = all.length > 1;
      _hasProjectSections = all.any((s) => s.owner == LibraryOwner.project);
      _sections = combined
          ? librarySections(ws, pods: showPods, projects: showProjects)
          : [
              LibrarySection(
                root: root,
                owner: project != null ? LibraryOwner.project : LibraryOwner.pod,
                title: _project?.title ?? _pod?.name ?? '',
                pod: _project?.podKey ?? pod,
                project: project,
                tree: libraryTree(ws, root: root),
              ),
            ];
    }
    return _sections;
  }

  var _hasPodSections = false;

  /// Whether the combined Library has a pod's or a project's library to show or hide (one with something in it).
  bool get hasPodSections {
    sections; // makes sure it is current
    return _hasPodSections;
  }

  var _hasProjectSections = false;

  /// Whether a project's library has something in it, to show or hide.
  bool get hasProjectSections {
    sections;
    return _hasProjectSections;
  }

  /// Whether the combined Library shows the pods' libraries below the workspace's (and, under them, the
  /// projects': [showProjects]).
  bool get showPods => nav.memory.libraryShowsPods;

  /// Whether it shows the projects' libraries under their pods. Without the pods', neither shows.
  bool get showProjects => nav.memory.libraryShowsProjects;

  /// Shows or hides the pods' libraries (the projects' go with them); remembered for the session. Hiding them
  /// leaves the workspace's alone, and New document and New folder go there.
  void setShowPods(bool show) {
    if (show == showPods) return;
    nav.memory.libraryShowsPods = show;
    _shownChanged();
  }

  /// Shows or hides the projects' libraries; remembered for the session.
  void setShowProjects(bool show) {
    if (show == showProjects) return;
    nav.memory.libraryShowsProjects = show;
    _shownChanged();
  }

  void _shownChanged() {
    _sectionsOf = null;
    // A cursor in a library no longer shown goes; new things then go to the workspace's.
    final at = cursor == null ? null : libraryRootOf(cursor!);
    if (at != null && !sections.any((s) => s.root == at)) cursor = null;
    notifyListeners();
    nav.memoryChanged(); // the sidebar's Library row counts what is shown
  }

  /// The row the keyboard is on (its [LibraryRow.id]: a path), if any. New things from the page's buttons go to
  /// its library.
  String? cursor;

  /// The library the page's New document and New folder make things in: the cursor's, else the first (the
  /// workspace's, or the one shown).
  String get newTarget => sections.isEmpty ? root : newTargetRoot(sections, cursor);

  /// The section New document and New folder go to, when there is more than one to tell apart.
  LibrarySection? get newTargetSection => combined ? sections.where((s) => s.root == newTarget).firstOrNull : null;

  /// Whether the workspace has document templates to start one from (`.templates/Documents/`, F-7).
  bool get hasTemplates {
    final ws = repository.workspace;
    return ws != null && documentTemplates(ws).isNotEmpty;
  }

  /// The new document or folder being named, if any.
  LibraryDraft? draft;

  /// The document or folder being renamed, if any.
  String? renaming;

  /// Why the last name was refused (shown under the field).
  String? error;

  Set<String> get _open => nav.memory.openLibraryFolders;
  Set<String> get _collapsed => nav.memory.collapsedLibrarySections;

  /// Whether the workspace can be written.
  bool get writable => repository.workspace?.info.writable ?? false;

  /// The rows on screen: in the combined Library each section's heading and what is in it, else the one tree.
  List<LibraryRow> get rows {
    final all = sections;
    if (all.isEmpty) return const [];
    return combined
        ? combinedLibraryRows(all, _open, _collapsed, draft: draft)
        : libraryRows(all.single.tree, _open, draft: draft);
  }

  /// Whether nothing is in any library shown: no document, no folder.
  bool get isEmpty => sections.every((s) => s.isEmpty);

  /// Opens or closes [path]: a folder, or a section (its library's folder). The cursor goes there.
  void toggle(String path) {
    final set = combined && isLibraryRoot(path) ? _collapsed : _open;
    // A section's memory is of the folded ones, a folder's of the open ones.
    if (!set.remove(path)) set.add(path);
    cursor = path;
    notifyListeners();
  }

  /// Shows the section of [path] (and, a project's, its pod's): something is being made or was put there.
  void _reveal(String path) {
    final root = libraryRootOf(path);
    final section = sections.where((s) => s.root == root).firstOrNull;
    if (section == null) return;
    _collapsed.remove(section.root);
    if (section.owner == LibraryOwner.project) {
      _collapsed.removeAll([
        for (final s in sections)
          if (s.owner == LibraryOwner.pod && s.pod == section.pod) s.root,
      ]);
    }
  }

  /// Moves the cursor [delta] rows (J/K, the arrows).
  void moveCursor(int delta) {
    final to = cursorAfter(rows, cursor, delta);
    if (to == cursor) return;
    cursor = to;
    notifyListeners();
  }

  /// → on the cursor's row: opens a closed folder or section; on an open one (or a document) moves on.
  void unfold() {
    final row = _cursorRow;
    final closed = switch (row) {
      EntryRow(:final entry, :final open) => entry.folder && !open,
      SectionRow(:final open) => !open,
      _ => false,
    };
    closed ? toggle(row!.id!) : moveCursor(1);
  }

  /// ← on the cursor's row: closes an open folder or section; else goes to the folder or section it is in.
  void fold() {
    final row = _cursorRow;
    if (row == null) return;
    final open = switch (row) {
      EntryRow(:final entry, :final open) => entry.folder && open,
      SectionRow(:final open) => open,
      _ => false,
    };
    if (open) return toggle(row.id!);
    final parent = parentRowOf(rows, row.id!);
    if (parent == null) return;
    cursor = parent;
    notifyListeners();
  }

  /// Enter on the cursor's row: opens a document; opens or closes a folder or section.
  void activate() {
    switch (_cursorRow) {
      case EntryRow(:final entry) when !entry.folder:
        open(entry.path);
      case final row?:
        toggle(row.id!);
      case null:
    }
  }

  LibraryRow? get _cursorRow => cursor == null ? null : rows.where((r) => r.id == cursor).firstOrNull;

  /// Starts naming a new document (or, with [folder], a folder) in [parent].
  void startNew(String parent, {required bool folder}) {
    draft = LibraryDraft(parent, folder: folder);
    renaming = null;
    error = null;
    if (!isLibraryRoot(parent)) _open.add(parent);
    _reveal(parent);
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
      if (to != null && cursor == from) cursor = to;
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

  /// Moves the document or folder at [path] into [folder] (dropped there: a folder, or a library itself, its own or
  /// another's), which opens to show it. What was open inside a moved folder stays open.
  Future<void> move(String path, String folder) async {
    if (!canMoveInto(path, folder)) return;
    final r = await repository.apply(MoveToFolder(path, folder));
    if (r is Applied) {
      final to = '$folder/${path.split('/').last}';
      if (!path.endsWith('.md')) nav.memory.openLibraryFolders = renamedOpen(_open, path, to);
      if (!isLibraryRoot(folder)) _open.add(folder);
      _reveal(folder);
      cursor = to;
    }
    notifyListeners();
  }

  /// Opens the document at [path].
  void open(String path) => nav.go(DocTarget(path));
}
