import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// One file in a workspace listing. [path] is workspace-relative and `/`-separated.
final class FileEntry {
  /// Creates an entry.
  const FileEntry(this.path, this.modified, this.size);

  /// Workspace-relative path, `/`-separated.
  final String path;

  /// Last modification time.
  final DateTime modified;

  /// Size in bytes.
  final int size;

  @override
  String toString() => 'FileEntry($path, $size B)';
}

/// The read side of workspace storage (TDP TD-3, §4.2.2). Everything above `io` reads through this.
abstract interface class VaultFs {
  /// Every file in the workspace (notes, boards and attachments), sorted by path, skipping what FORMAT.md F-4
  /// excludes.
  Future<List<FileEntry>> list();

  /// The text of [path] (workspace-relative), or `null` if it doesn't exist. Malformed UTF-8 is replaced, never
  /// thrown.
  Future<String?> read(String path);
}

/// Whether FORMAT.md F-4 excludes [path] (workspace-relative, `/`-separated): any folder or file whose name starts
/// with `.`, which covers `.obsidian/`, `.trash/`, `.git/` and `.tickify-tmp-*`.
bool isExcludedPath(String path) => path.split('/').any((s) => s.startsWith('.'));

/// Whether [path] is read as a note or board (`.md` or `Board.base`); anything else listed is an attachment (F-4).
bool isNoteOrBoard(String path) => path.endsWith('.md') || path.endsWith('/Board.base') || path == 'Board.base';

/// SHA-256 of [text]'s UTF-8 bytes, as lowercase hex.
String hashText(String text) => sha256.convert(utf8.encode(text)).toString();

/// A workspace on the local disk.
final class LocalFs implements VaultFs {
  /// A workspace rooted at [root].
  LocalFs(String root) : root = p.normalize(p.absolute(root));

  /// Absolute, normalized workspace root.
  final String root;

  @override
  Future<List<FileEntry>> list() async {
    final out = <FileEntry>[];
    await for (final e in Directory(root).list(recursive: true, followLinks: false)) {
      if (e is! File) continue;
      final rel = p.posix.joinAll(p.split(p.relative(e.path, from: root)));
      if (isExcludedPath(rel)) continue;
      final st = await e.stat();
      out.add(FileEntry(rel, st.modified, st.size));
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }

  @override
  Future<String?> read(String path) async {
    final f = File(p.joinAll([root, ...path.split('/')]));
    if (!await f.exists()) return null;
    return utf8.decode(await f.readAsBytes(), allowMalformed: true);
  }
}

/// An in-memory workspace for tests. Keys are workspace-relative paths.
final class MemoryFs implements VaultFs {
  /// A workspace holding [files] (path → text), all stamped with [modified] (default: the epoch).
  MemoryFs([Map<String, String> files = const {}, DateTime? modified])
    : _files = Map.of(files),
      _modified = modified ?? DateTime.fromMillisecondsSinceEpoch(0);

  final Map<String, String> _files;
  final DateTime _modified;

  @override
  Future<List<FileEntry>> list() async {
    final paths = _files.keys.where((k) => !isExcludedPath(k)).toList()..sort();
    return [for (final k in paths) FileEntry(k, _modified, utf8.encode(_files[k]!).length)];
  }

  @override
  Future<String?> read(String path) async => _files[path];
}
