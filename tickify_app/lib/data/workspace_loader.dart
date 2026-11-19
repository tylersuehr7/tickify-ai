import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tickify_core/tickify_core.dart';

/// Bump when parsed-note JSON or the parser changes: every cached note is then re-parsed.
const cacheVersion = 2;

/// The app's own folder (caches, note history, recents, appearance): `~/Library/Application Support/TickifyAI` for the
/// installed app, `TickifyAI Dev` for debug and profile builds, so `flutter run` on test workspaces never touches the
/// recents and history of the app in daily use.
String appSupportDir({bool release = kReleaseMode}) =>
    p.join(Platform.environment['HOME']!, 'Library', 'Application Support', release ? 'TickifyAI' : 'TickifyAI Dev');

/// How long a connection to the cache waits for another writer (the loader, lint and search all write to it, each from
/// its own isolate) before giving up.
const cacheBusyTimeout = 'PRAGMA busy_timeout = 10000';

/// The cache file for [root] (TDP TD-12): `<appSupport>/<sha1(root)>/cache.sqlite`.
String cachePathFor(String root, {String? baseDir}) =>
    p.join(baseDir ?? appSupportDir(), sha1.convert(utf8.encode(p.normalize(root))).toString(), 'cache.sqlite');

/// What a load did.
class LoadStats {
  /// Creates stats.
  const LoadStats({required this.ms, required this.parsed, required this.cached, required this.files});

  /// Wall time in milliseconds.
  final double ms;

  /// Notes read and parsed.
  final int parsed;

  /// Notes taken from the cache.
  final int cached;

  /// Files listed.
  final int files;

  @override
  String toString() => '${ms.toStringAsFixed(1)} ms: $parsed parsed, $cached cached, $files files';
}

/// A loaded workspace and how it was loaded.
class Loaded {
  /// Creates the result.
  const Loaded(this.workspace, this.stats);

  /// The workspace.
  final Workspace workspace;

  /// The stats.
  final LoadStats stats;
}

/// Loads [root] using the cache at [cachePath]: notes whose path, mtime and size match a cached row are decoded, the
/// rest read and parsed; changed rows are written back and vanished files dropped. Synchronous, for `Isolate.run`.
Loaded loadWithCache(String root, String cachePath) {
  final sw = Stopwatch()..start();
  Directory(p.dirname(cachePath)).createSync(recursive: true);
  final db = sqlite3.open(cachePath);
  try {
    // The busy timeout first: switching to WAL needs the file's lock too, and the search index may hold it.
    db.execute(cacheBusyTimeout);
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT)');
    db.execute('CREATE TABLE IF NOT EXISTS notes (path TEXT PRIMARY KEY, mtime INTEGER, size INTEGER, parsed TEXT)');
    final version = db.select("SELECT value FROM meta WHERE key = 'version'").firstOrNull?['value'];
    if (version != '$cacheVersion') {
      db.execute('DELETE FROM notes');
      db.execute("INSERT OR REPLACE INTO meta VALUES ('version', '$cacheVersion'), ('root', ?)", [root]);
    }
    final cached = <String, (int, int, String)>{
      for (final r in db.select('SELECT path, mtime, size, parsed FROM notes'))
        r['path'] as String: (r['mtime'] as int, r['size'] as int, r['parsed'] as String),
    };
    final notes = <String, Note>{};
    final others = <String>[];
    final fresh = <(String, int, int, Note)>[];
    final folders = <String>{};
    final boards = <String, String>{};
    var files = 0, parsed = 0, fromCache = 0;
    for (final (rel, file) in _walk(root, folders)) {
      files++;
      if (!rel.endsWith('.md')) {
        others.add(rel);
        if (isBoardPath(rel)) {
          try {
            boards[rel] = file.readAsStringSync(); // small, and not cached: a board isn't a note
          } on FileSystemException {
            // moved or deleted since the listing; the watcher will catch up
          }
        }
        continue;
      }
      final st = file.statSync();
      if (st.type == FileSystemEntityType.notFound) continue; // moved or deleted since the listing
      final mtime = st.modified.microsecondsSinceEpoch, size = st.size;
      final c = cached.remove(rel);
      if (c != null && c.$1 == mtime && c.$2 == size) {
        notes[rel] = Note.fromJson(jsonDecode(c.$3) as Map<String, Object?>);
        fromCache++;
      } else {
        final List<int> bytes;
        try {
          bytes = file.readAsBytesSync();
        } on FileSystemException {
          continue; // moved or deleted since the listing; the watcher will catch up
        }
        final n = parseNote(rel, utf8.decode(bytes, allowMalformed: true));
        notes[rel] = n;
        fresh.add((rel, mtime, size, n));
        parsed++;
      }
    }
    if (fresh.isNotEmpty || cached.isNotEmpty) {
      db.execute('BEGIN IMMEDIATE'); // the write lock up front (see SearchIndex._apply)
      final put = db.prepare('INSERT OR REPLACE INTO notes VALUES (?, ?, ?, ?)');
      for (final (rel, mtime, size, n) in fresh) {
        put.execute([rel, mtime, size, jsonEncode(n.toJson())]);
      }
      put.close();
      final drop = db.prepare('DELETE FROM notes WHERE path = ?');
      for (final gone in cached.keys) {
        drop.execute([gone]);
      }
      drop.close();
      db.execute('COMMIT');
    }
    others.sort();
    final ws = Workspace.fromNotes(notes, others, folders: folders, boards: boards);
    return Loaded(ws, LoadStats(ms: sw.elapsedMicroseconds / 1000, parsed: parsed, cached: fromCache, files: files));
  } finally {
    db.close();
  }
}

/// Lint for [root] as it is on disk (PRD LT-1), for a background isolate: loads through the cache (re-parsing only
/// files that changed, which also keeps the cache current), then runs every rule.
List<Problem> lintFromDisk(String root, String cachePath, DateTime now) =>
    lint(loadWithCache(root, cachePath).workspace, now: now);

/// Every non-excluded file under [root] (format/v1.md F-4), with its `/`-separated relative path; the folders go in
/// [folders] (a Library folder exists even when empty, F-37).
List<(String, File)> _walk(String root, Set<String> folders) {
  final out = <(String, File)>[];
  final prefix = root.length + 1;
  void walk(Directory d) {
    for (final e in d.listSync(followLinks: false)) {
      final name = p.basename(e.path);
      if (name.startsWith('.')) continue;
      if (e is Directory) {
        folders.add(e.path.substring(prefix));
        walk(e);
      } else if (e is File) {
        out.add((e.path.substring(prefix), e));
      }
    }
  }

  walk(Directory(root));
  return out;
}
