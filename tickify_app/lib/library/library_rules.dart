/// Which rows the Library shows: its tree flattened as far as its folders are open, with the field for a new
/// document or folder where it will go. The combined Library shows every library (the workspace's, each pod's, each
/// project's) as a section with a heading; a single one is its rows alone.
library;

import 'package:tickify_core/tickify_core.dart';

/// A new document or folder being named, in [parent] (`_Library` or a folder in it).
final class LibraryDraft {
  /// Creates a draft.
  const LibraryDraft(this.parent, {required this.folder});

  /// Where it goes.
  final String parent;

  /// Whether it is a folder (else a document).
  final bool folder;

  @override
  bool operator ==(Object other) => other is LibraryDraft && other.parent == parent && other.folder == folder;

  @override
  int get hashCode => Object.hash(parent, folder);
}

/// One row of the Library on screen, [depth] levels in.
sealed class LibraryRow {
  const LibraryRow(this.depth);

  /// How far in it is (0: directly in the Library).
  final int depth;

  /// What tells it from the other rows: an entry's path, a section's library folder; null for a row the keyboard
  /// skips (a field, an empty section's line).
  String? get id => null;
}

/// A folder or document.
final class EntryRow extends LibraryRow {
  /// Creates the row.
  const EntryRow(this.entry, super.depth, {this.open = false});

  /// What it shows.
  final LibraryEntry entry;

  /// Whether a folder's contents are shown below it.
  final bool open;

  @override
  String get id => entry.path;
}

/// The field a new document or folder is named in.
final class DraftRow extends LibraryRow {
  /// Creates the row.
  const DraftRow(this.draft, super.depth);

  /// What is being made.
  final LibraryDraft draft;
}

/// The heading of a section of the combined Library: a library's owner, its documents below while [open].
final class SectionRow extends LibraryRow {
  /// Creates the row.
  const SectionRow(this.section, super.depth, {required this.open, required this.documents});

  /// The library.
  final LibrarySection section;

  /// Whether its rows are shown below it.
  final bool open;

  /// How many documents it holds (a pod's: its projects' too, as a folder counts what is in its folders).
  final int documents;

  @override
  String get id => section.root;
}

/// The one quiet line of a section with nothing in it: the workspace's (an empty pod's or project's has no section).
final class EmptyRow extends LibraryRow {
  /// Creates the row.
  const EmptyRow(this.section, super.depth);

  /// The library.
  final LibrarySection section;
}

/// Whose a library is.
enum LibraryOwner {
  /// The workspace's own (`Library/`).
  workspace,

  /// A pod's (`Pods/<ID>/Library/`).
  pod,

  /// A project's (`Pods/<ID>/Projects/<P>/Library/`).
  project,
}

/// One library, as a section of the combined Library.
final class LibrarySection {
  /// Creates a section.
  const LibrarySection({
    required this.root,
    required this.owner,
    required this.title,
    required this.tree,
    this.pod,
    this.project,
    this.projectStatus,
  });

  /// The library's folder.
  final String root;

  /// Whose it is.
  final LibraryOwner owner;

  /// Its heading: Workspace, the pod's name, the project's title.
  final String title;

  /// What is in it.
  final LibraryEntry tree;

  /// The pod's key (a project's library: its pod's); null for the workspace's.
  final String? pod;

  /// The project's ID, for a project's.
  final String? project;

  /// The project's status, for a project's (its mark).
  final String? projectStatus;

  /// Whether nothing is in it: no document, no folder.
  bool get isEmpty => tree.children.isEmpty;
}

/// Every library of [ws] as the combined Library's sections: the workspace's first, then each pod's (pods by name),
/// each followed by its projects' (by ID). A library with nothing in it is left out: a project's (its first document
/// is made in its own Library tab) and a pod's (in the pod's own Library), unless one of the pod's projects has
/// something, which then shows under the pod's heading. The workspace's always shows, to make or drop things there.
List<LibrarySection> librarySections(Workspace ws, {bool pods = true, bool projects = true}) {
  final sorted = ws.pods.values.toList()
    ..sort((a, b) {
      final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  final all = ws.projects.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  // Projects' libraries are under their pods': without the pods', neither shows.
  final showProjects = pods && projects;
  final out = [
    LibrarySection(root: libraryFolder, owner: LibraryOwner.workspace, title: 'Workspace', tree: libraryTree(ws)),
  ];
  for (final pod in pods ? sorted : const <Pod>[]) {
    final own = libraryTree(ws, root: podLibrary(pod));
    final ofProjects = [
      for (final p in showProjects ? all : const <Project>[])
        if (p.podKey == pod.key)
          if (libraryTree(ws, root: projectLibrary(p)) case final tree when tree.children.isNotEmpty)
            LibrarySection(
              root: projectLibrary(p),
              owner: LibraryOwner.project,
              title: p.title,
              pod: pod.key,
              project: p.id,
              projectStatus: projectStatus(p),
              tree: tree,
            ),
    ];
    // A pod with nothing in its library, and none of whose projects has anything, has no section.
    if (own.children.isEmpty && ofProjects.isEmpty) continue;
    out
      ..add(LibrarySection(root: podLibrary(pod), owner: LibraryOwner.pod, title: pod.name, pod: pod.key, tree: own))
      ..addAll(ofProjects);
  }
  return out;
}

/// The combined Library's rows: each of [sections] under its heading (a project's a level in, under its pod), its
/// rows below unless it is in [collapsed] (its library folder). A folded pod hides its projects' too. The workspace's
/// with nothing in it says so in one line; a pod's heading shown only for its projects' has just those under it. A
/// [draft] shows where it will go, opening the sections above it.
List<LibraryRow> combinedLibraryRows(
  List<LibrarySection> sections,
  Set<String> open,
  Set<String> collapsed, {
  LibraryDraft? draft,
}) {
  final draftRoot = draft == null ? null : libraryRootOf(draft.parent);
  final draftPod = sections.where((s) => s.root == draftRoot).firstOrNull?.pod;
  bool isOpen(LibrarySection s) =>
      !collapsed.contains(s.root) || s.root == draftRoot || (s.owner == LibraryOwner.pod && s.pod == draftPod);
  final out = <LibraryRow>[];
  for (final (k, s) in sections.indexed) {
    final nested = s.owner == LibraryOwner.project;
    final depth = nested ? 1 : 0;
    if (nested) {
      final pod = sections.where((x) => x.owner == LibraryOwner.pod && x.pod == s.pod).firstOrNull;
      if (pod != null && !isOpen(pod)) continue;
    }
    final shown = isOpen(s);
    // A pod's own, then its projects' (they follow it).
    final under = s.owner != LibraryOwner.pod
        ? const <LibrarySection>[]
        : sections.skip(k + 1).takeWhile((x) => x.owner == LibraryOwner.project).toList();
    out.add(
      SectionRow(
        s,
        depth,
        open: shown,
        documents: documentCount(s.tree) + under.fold(0, (n, x) => n + documentCount(x.tree)),
      ),
    );
    if (!shown) continue;
    final rows = libraryRows(s.tree, open, draft: draft, depth: depth + 1);
    if (rows.isEmpty && under.isEmpty) out.add(EmptyRow(s, depth + 1));
    out.addAll(rows);
  }
  return out;
}

/// How many documents and folders [sections] hold between them.
({int documents, int folders}) libraryTotals(Iterable<LibrarySection> sections) => (
  documents: sections.fold(0, (n, s) => n + documentCount(s.tree)),
  folders: sections.fold(0, (n, s) => n + folderCount(s.tree)),
);

/// How many folders are in [folder], at any depth.
int folderCount(LibraryEntry folder) => folder.children.fold(0, (n, e) => n + (e.folder ? 1 + folderCount(e) : 0));

/// The library a new document or folder goes to from the page's own buttons: the one the cursor is in ([cursor]: a
/// row's [LibraryRow.id]), the first of [sections] (the workspace's) when it is nowhere.
String newTargetRoot(List<LibrarySection> sections, String? cursor) {
  final root = cursor == null ? null : libraryRootOf(cursor);
  return sections.any((s) => s.root == root) ? root! : sections.first.root;
}

/// Where something dropped on [row] goes: into a folder, beside a document, to the top of a section's library.
String dropFolderOf(LibraryRow row) => switch (row) {
  EntryRow(:final entry) => entry.folder ? entry.path : parentFolder(entry.path),
  SectionRow(:final section) || EmptyRow(:final section) => section.root,
  DraftRow(:final draft) => draft.parent,
};

/// The row the cursor goes to from [cursor], [delta] rows on among those it can stand on (not a field or an empty
/// section's line), stopping at the ends. From nowhere it starts at the first (or, going up, the last).
String? cursorAfter(List<LibraryRow> rows, String? cursor, int delta) {
  final ids = [for (final r in rows) ?r.id];
  if (ids.isEmpty) return null;
  final at = cursor == null ? -1 : ids.indexOf(cursor);
  if (at < 0) return delta < 0 ? ids.last : ids.first;
  return ids[(at + delta).clamp(0, ids.length - 1)];
}

/// The row that holds the row [id]: its folder, or its section's heading (a project's section: its pod's). Null at
/// the top.
String? parentRowOf(List<LibraryRow> rows, String id) {
  final at = rows.indexWhere((r) => r.id == id);
  if (at < 0) return null;
  for (var k = at - 1; k >= 0; k--) {
    if (rows[k].depth < rows[at].depth && rows[k].id != null) return rows[k].id;
  }
  return null;
}

/// The rows of [root] (the Library) with the folders in [open] showing what is in them. A [draft] comes first in its
/// folder, which shows its contents while it does.
List<LibraryRow> libraryRows(LibraryEntry root, Set<String> open, {LibraryDraft? draft, int depth = 0}) {
  final out = <LibraryRow>[];
  void add(LibraryEntry folder, int depth) {
    if (draft != null && draft.parent == folder.path) out.add(DraftRow(draft, depth));
    for (final e in folder.children) {
      final shown = e.folder && (open.contains(e.path) || (draft != null && draft.parent == e.path));
      out.add(EntryRow(e, depth, open: shown));
      if (shown) add(e, depth + 1);
    }
  }

  add(root, depth);
  return out;
}

/// How many documents are in [folder], at any depth.
int documentCount(LibraryEntry folder) => folder.children.fold(0, (n, e) => n + (e.folder ? documentCount(e) : 1));

/// [open] with every folder at or under [from] moved to [to] (a folder was renamed: what was open stays open).
Set<String> renamedOpen(Set<String> open, String from, String to) => {
  for (final f in open)
    if (f == from) to else if (f.startsWith('$from/')) '$to${f.substring(from.length)}' else f,
};

/// The folder [path] is in.
String parentFolder(String path) => path.substring(0, path.lastIndexOf('/'));

/// Whether the document or folder at [path] can be dropped into [folder]: somewhere it is not already, and (a
/// folder) not into itself or a folder inside it.
bool canMoveInto(String path, String folder) =>
    path != folder && !folder.startsWith('$path/') && parentFolder(path) != folder;
