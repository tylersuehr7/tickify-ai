/// Which rows the Library shows: its tree flattened as far as its folders are open, with the field for a new
/// document or folder where it will go.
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
}

/// A folder or document.
final class EntryRow extends LibraryRow {
  /// Creates the row.
  const EntryRow(this.entry, super.depth, {this.open = false});

  /// What it shows.
  final LibraryEntry entry;

  /// Whether a folder's contents are shown below it.
  final bool open;
}

/// The field a new document or folder is named in.
final class DraftRow extends LibraryRow {
  /// Creates the row.
  const DraftRow(this.draft, super.depth);

  /// What is being made.
  final LibraryDraft draft;
}

/// The rows of [root] (the Library) with the folders in [open] showing what is in them. A [draft] comes first in its
/// folder, which shows its contents while it does.
List<LibraryRow> libraryRows(LibraryEntry root, Set<String> open, {LibraryDraft? draft}) {
  final out = <LibraryRow>[];
  void add(LibraryEntry folder, int depth) {
    if (draft != null && draft.parent == folder.path) out.add(DraftRow(draft, depth));
    for (final e in folder.children) {
      final shown = e.folder && (open.contains(e.path) || (draft != null && draft.parent == e.path));
      out.add(EntryRow(e, depth, open: shown));
      if (shown) add(e, depth + 1);
    }
  }

  add(root, 0);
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
