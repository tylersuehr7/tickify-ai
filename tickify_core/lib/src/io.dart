import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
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
  /// Every file in the workspace (notes, boards and attachments), sorted by path, skipping what format/v2.md F-4
  /// excludes.
  Future<List<FileEntry>> list();

  /// Like [list], paths only (no stat per file): what loading needs.
  Future<List<String>> listPaths();

  /// The text of [path] (workspace-relative), or `null` if it doesn't exist. Malformed UTF-8 is replaced, never
  /// thrown.
  Future<String?> read(String path);

  /// Writes [text] to [path] atomically (format/v2.md F-38, TDP TD-4): a temp file in the same folder renamed over the
  /// original. With [baseHash], only if the file's current hash equals it: otherwise nothing is written and the
  /// result is [Stale] (or [Missing] if the file is gone). Without [baseHash] the file is created or replaced.
  Future<WriteOutcome> writeAtomic(String path, String text, {String? baseHash});

  /// Creates [path] with [text] only if no file is there (TDP TD-7) and, with [unique], no file in any of the
  /// folders [within] has a name starting with [unique] (an issue ID is reserved, not just a filename). Returns
  /// false otherwise.
  Future<bool> createExclusive(String path, String text, {String? unique, List<String> within = const []});

  /// Moves [from] to [to], creating folders. A rename that only changes case goes through a temporary name (R-5).
  /// Throws [StateError] if [to] is a different existing file or, with [unique], if another file in any of the
  /// folders [within] has a name starting with [unique] (the issue ID the move gives it is taken, as in
  /// [createExclusive]).
  Future<void> move(String from, String to, {String? unique, List<String> within = const []});

  /// Deletes [path] if its hash is still [baseHash] (undoing a create). [Written] means deleted.
  Future<WriteOutcome> delete(String path, {required String baseHash});

  /// Every folder in the workspace, sorted, skipping what format/v2.md F-4 excludes (empty ones included: F-33).
  Future<List<String>> listFolders();

  /// Creates the folder [path] and any missing parents. False when a file or folder is already there.
  Future<bool> makeFolder(String path);

  /// Removes the folder [path] if it is empty (undoing [makeFolder]). False when it is missing or not empty.
  Future<bool> removeFolder(String path);

  /// Moves the folder [from], with everything in it, to [to] (creating [to]'s parents). False when [from] is missing
  /// or something is already at [to]; a rename that only changes case goes through a temporary name.
  Future<bool> moveFolder(String from, String to);
}

/// The outcome of [VaultFs.writeAtomic].
sealed class WriteOutcome {
  const WriteOutcome();
}

/// Written; [hash] is the new text's hash.
final class Written extends WriteOutcome {
  /// Creates the outcome.
  const Written(this.hash);

  /// `hashText` of what was written.
  final String hash;
}

/// Not written: the file changed since it was read. [currentHash] is its hash now.
final class Stale extends WriteOutcome {
  /// Creates the outcome.
  const Stale(this.currentHash);

  /// The file's hash now.
  final String currentHash;
}

/// Not written: the file no longer exists.
final class Missing extends WriteOutcome {
  /// The single missing value.
  const Missing();
}

/// The workspace's templates folder (format/v2.md F-7): the one name starting with `.` that is read.
const templatesFolder = '.templates';

/// Whether format/v2.md F-4 excludes [path] (workspace-relative, `/`-separated): any folder or file whose name starts
/// with `.` (`.obsidian/`, `.trash/`, `.git/`, `.tickify-tmp-*`), except `.templates/` at the workspace root.
bool isExcludedPath(String path) {
  final parts = path.split('/');
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].startsWith('.') && !(i == 0 && parts[i] == templatesFolder)) return true;
  }
  return false;
}

/// SHA-256 of [text]'s UTF-8 bytes, as lowercase hex.
String hashText(String text) => sha256.convert(utf8.encode(text)).toString();

/// A workspace on the local disk.
final class LocalFs implements VaultFs {
  /// A workspace rooted at [root].
  LocalFs(String root) : root = p.normalize(p.absolute(root));

  /// Absolute, normalized workspace root.
  final String root;

  // Reads use synchronous calls: Dart's async file operations cost tens of microseconds each, which dominated
  // loading a 1,000-issue workspace (TAI-038). The API stays async.
  @override
  Future<List<FileEntry>> list() async {
    final out = <FileEntry>[];
    for (final (rel, f) in _walk()) {
      final st = (f as File).statSync();
      out.add(FileEntry(rel, st.modified, st.size));
    }
    return out;
  }

  @override
  Future<List<String>> listPaths() async => [for (final (rel, _) in _walk()) rel];

  @override
  Future<List<String>> listFolders() async => _walk(folders: true).map((e) => e.$1).toList();

  String _rel(String absolute) {
    final rel = absolute.substring(root.length + 1);
    return Platform.pathSeparator == '/' ? rel : p.posix.joinAll(p.split(rel));
  }

  /// Files (or, with [folders], folders) under the root, by relative path.
  List<(String, FileSystemEntity)> _walk({bool folders = false}) {
    final out = <(String, FileSystemEntity)>[];
    void walk(Directory d) {
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1);
        if (name.startsWith('.') && isExcludedPath(_rel(e.path))) continue;
        if (e is Directory) {
          if (folders) out.add((_rel(e.path), e));
          walk(e);
        } else if (e is File && !folders) {
          out.add((_rel(e.path), e));
        }
      }
    }

    walk(Directory(root));
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  @override
  Future<String?> read(String path) async {
    try {
      return utf8.decode(_file(path).readAsBytesSync(), allowMalformed: true);
    } on FileSystemException {
      return null;
    }
  }

  /// Test hook: called after the temp file is written and before the rename (to simulate a crash there).
  @visibleForTesting
  void Function()? debugAfterTempWrite;

  static int _counter = 0;

  /// In-process queue per workspace root: the OS lock below excludes other processes, not other calls in this one.
  static final _queues = <String, Future<void>>{};

  File _file(String path) => File(p.joinAll([root, ...path.split('/')]));

  /// Runs [body] holding the workspace's write lock: an advisory `flock` on `<root>/.tickify-lock` (hidden, so F-4
  /// ignores it) plus an in-process queue. TickifyAI writers exclude each other around check-and-rename; other
  /// editors are still caught by the base-hash check. The OS releases the lock if the process dies.
  Future<T> _locked<T>(Future<T> Function() body) async {
    final previous = _queues[root] ?? Future<void>.value();
    final done = Completer<void>();
    _queues[root] = done.future;
    await previous;
    RandomAccessFile? raf;
    try {
      raf = await File(p.join(root, '.tickify-lock')).open(mode: FileMode.append);
      await raf.lock(FileLock.blockingExclusive);
      return await body();
    } finally {
      await raf?.unlock();
      await raf?.close();
      done.complete();
    }
  }

  @override
  Future<WriteOutcome> writeAtomic(String path, String text, {String? baseHash}) async {
    final f = _file(path);
    if (baseHash != null) {
      if (!await f.exists()) return const Missing();
      final current = hashText(utf8.decode(await f.readAsBytes(), allowMalformed: true));
      if (current != baseHash) return Stale(current);
    }
    await f.parent.create(recursive: true);
    final tmp = File(p.join(f.parent.path, '.tickify-tmp-${p.basename(f.path)}.$pid-${_counter++}'));
    await tmp.writeAsString(text, flush: true);
    debugAfterTempWrite?.call();
    return _locked(() async {
      if (baseHash != null) {
        // Check again under the lock, right before the rename: TickifyAI writers can't interleave here, and the
        // window for other editors (TO-3) is the rename itself.
        final again = await f.exists() ? hashText(utf8.decode(await f.readAsBytes(), allowMalformed: true)) : null;
        if (again != baseHash) {
          await tmp.delete();
          return again == null ? const Missing() : Stale(again);
        }
      }
      await tmp.rename(f.path);
      return Written(hashText(text));
    });
  }

  @override
  Future<bool> createExclusive(String path, String text, {String? unique, List<String> within = const []}) =>
      _locked(() async {
        final f = _file(path);
        if (unique != null && await _nameTaken(unique, within)) return false;
        await f.parent.create(recursive: true);
        try {
          await f.create(exclusive: true);
        } on FileSystemException {
          return false;
        }
        await f.writeAsString(text, flush: true);
        return true;
      });

  /// Whether a file in one of the folders [within], other than [except], has a name starting with [unique].
  Future<bool> _nameTaken(String unique, List<String> within, {String? except}) async {
    final skip = except == null ? null : _file(except).path;
    for (final folder in within) {
      final d = _dir(folder);
      if (!await d.exists()) continue;
      await for (final e in d.list()) {
        if (e.path != skip && p.basename(e.path).startsWith(unique)) return true;
      }
    }
    return false;
  }

  @override
  Future<void> move(String from, String to, {String? unique, List<String> within = const []}) => _locked(() async {
    if (unique != null && await _nameTaken(unique, within, except: from)) {
      throw StateError('a file named $unique… already exists');
    }
    await _move(from, to);
  });

  @override
  Future<WriteOutcome> delete(String path, {required String baseHash}) => _locked(() async {
    final f = _file(path);
    if (!await f.exists()) return const Missing();
    final current = hashText(utf8.decode(await f.readAsBytes(), allowMalformed: true));
    if (current != baseHash) return Stale(current);
    await f.delete();
    return Written(hashText(''));
  });

  Directory _dir(String path) => Directory(p.joinAll([root, ...path.split('/')]));

  @override
  Future<bool> makeFolder(String path) => _locked(() async {
    final d = _dir(path);
    if (FileSystemEntity.typeSync(d.path, followLinks: false) != FileSystemEntityType.notFound) return false;
    await d.create(recursive: true);
    return true;
  });

  @override
  Future<bool> removeFolder(String path) => _locked(() async {
    final d = _dir(path);
    if (!await d.exists() || !(await d.list().isEmpty)) return false;
    await d.delete();
    return true;
  });

  @override
  Future<bool> moveFolder(String from, String to) => _locked(() async {
    final src = _dir(from), dst = _dir(to);
    if (from == to) return true;
    if (!await src.exists()) return false;
    final caseOnly = from.toLowerCase() == to.toLowerCase();
    if (!caseOnly && FileSystemEntity.typeSync(dst.path, followLinks: false) != FileSystemEntityType.notFound) {
      return false;
    }
    await dst.parent.create(recursive: true);
    if (caseOnly) {
      final tmp = p.join(src.parent.path, '.tickify-tmp-move-$pid-${_counter++}');
      await (await src.rename(tmp)).rename(dst.path);
    } else {
      await src.rename(dst.path);
    }
    return true;
  });

  Future<void> _move(String from, String to) async {
    final src = _file(from), dst = _file(to);
    if (from == to) return;
    final caseOnly = from.toLowerCase() == to.toLowerCase();
    if (!caseOnly && await dst.exists()) throw StateError('$to already exists');
    await dst.parent.create(recursive: true);
    if (caseOnly) {
      final tmp = p.join(src.parent.path, '.tickify-tmp-move-$pid-${_counter++}');
      await (await src.rename(tmp)).rename(dst.path);
    } else {
      await src.rename(dst.path);
    }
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

  /// Folders made with [makeFolder] (others are implied by the files in them).
  final _folders = <String>{};

  Set<String> get _allFolders => {
    ..._folders,
    for (final f in _files.keys)
      for (var i = f.indexOf('/'); i > 0; i = f.indexOf('/', i + 1)) f.substring(0, i),
  };

  bool _taken(String path) => _files.containsKey(path) || _allFolders.contains(path);

  @override
  Future<List<String>> listFolders() async => _allFolders.where((f) => !isExcludedPath(f)).toList()..sort();

  @override
  Future<bool> makeFolder(String path) async {
    if (_taken(path)) return false;
    for (var i = path.indexOf('/'); i > 0; i = path.indexOf('/', i + 1)) {
      _folders.add(path.substring(0, i)); // its parents, as on a disk
    }
    _folders.add(path);
    return true;
  }

  @override
  Future<bool> removeFolder(String path) async {
    final inside = '$path/';
    if (!_allFolders.contains(path) || _allFolders.any((f) => f.startsWith(inside))) return false;
    if (_files.keys.any((f) => f.startsWith(inside))) return false;
    _folders.remove(path);
    return true;
  }

  @override
  Future<bool> moveFolder(String from, String to) async {
    if (from == to) return true;
    if (!_allFolders.contains(from)) return false;
    if (from.toLowerCase() != to.toLowerCase() && _taken(to)) return false;
    String moved(String path) => path == from ? to : '$to${path.substring(from.length)}';
    bool inside(String path) => path == from || path.startsWith('$from/');
    for (final f in _files.keys.where(inside).toList()) {
      _files[moved(f)] = _files.remove(f)!;
    }
    final folders = _folders.where(inside).toList();
    _folders
      ..removeAll(folders)
      ..addAll(folders.map(moved))
      ..add(to);
    return true;
  }

  @override
  Future<List<FileEntry>> list() async {
    final paths = _files.keys.where((k) => !isExcludedPath(k)).toList()..sort();
    return [for (final k in paths) FileEntry(k, _modified, utf8.encode(_files[k]!).length)];
  }

  @override
  Future<String?> read(String path) async => _files[path];

  @override
  Future<List<String>> listPaths() async => [for (final e in await list()) e.path];

  /// Test hook: called with the path before each write is checked, so a test can change the file in between.
  @visibleForTesting
  void Function(String path)? beforeWrite;

  /// Replaces or removes a file directly, bypassing every check (tests use it to play another writer).
  void put(String path, String? text) => text == null ? _files.remove(path) : _files[path] = text;

  @override
  Future<WriteOutcome> writeAtomic(String path, String text, {String? baseHash}) async {
    beforeWrite?.call(path);
    if (baseHash != null) {
      final current = _files[path];
      if (current == null) return const Missing();
      if (hashText(current) != baseHash) return Stale(hashText(current));
    }
    _files[path] = text;
    return Written(hashText(text));
  }

  @override
  Future<bool> createExclusive(String path, String text, {String? unique, List<String> within = const []}) async {
    beforeWrite?.call(path);
    if (_files.containsKey(path)) return false;
    if (unique != null && _nameTaken(unique, within)) return false;
    _files[path] = text;
    return true;
  }

  /// Whether a file in one of the folders [within], other than [except], has a name starting with [unique].
  bool _nameTaken(String unique, List<String> within, {String? except}) => _files.keys.any(
    (k) => k != except && within.contains(p.posix.dirname(k)) && p.posix.basename(k).startsWith(unique),
  );

  @override
  Future<WriteOutcome> delete(String path, {required String baseHash}) async {
    beforeWrite?.call(path);
    final current = _files[path];
    if (current == null) return const Missing();
    if (hashText(current) != baseHash) return Stale(hashText(current));
    _files.remove(path);
    return Written(hashText(''));
  }

  @override
  Future<void> move(String from, String to, {String? unique, List<String> within = const []}) async {
    if (from == to) return;
    final text = _files[from];
    if (text == null) throw StateError('$from does not exist');
    if (unique != null && _nameTaken(unique, within, except: from)) {
      throw StateError('a file named $unique… already exists');
    }
    if (from.toLowerCase() != to.toLowerCase() && _files.containsKey(to)) throw StateError('$to already exists');
    _files
      ..remove(from)
      ..[to] = text;
  }
}
