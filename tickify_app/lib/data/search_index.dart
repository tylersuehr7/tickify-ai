import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:tickify_core/tickify_core.dart';

import 'workspace_loader.dart';

/// A full-text search hit (UX-10).
class SearchHit {
  /// Creates a hit.
  const SearchHit(this.path, this.kind, this.title, this.snippet);

  /// Workspace-relative path.
  final String path;

  /// The note's kind (results are grouped by it).
  final NoteKind kind;

  /// Its title.
  final String title;

  /// The matching text, with the match between `\u0001` and `\u0002`.
  final String snippet;
}

/// One note's searchable fields, as sent to the indexing isolate.
/// [skip] holds the lines left out of the body (frontmatter end is [start]); the isolate does the splitting.
typedef SearchRow = ({String path, String kind, String title, String text, int start, List<int> skip});

/// The FTS5 index in the workspace cache (TDP TD-12, the `notes_fts` table): path, title and body of every issue,
/// milestone, project README and doc. [sync] sends only notes that changed since the last sync (unchanged notes keep
/// their identity across reloads) to a background isolate; [search] runs on the calling isolate.
class SearchIndex {
  /// Opens the index in the cache at [cachePath].
  SearchIndex(this.cachePath) : _db = sqlite3.open(cachePath) {
    _db.execute(cacheBusyTimeout);
    _db.execute('PRAGMA journal_mode = WAL');
    _ensureSchema(_db);
  }

  /// The cache file.
  final String cachePath;
  final Database _db;
  Map<String, Note> _indexed = const {};
  Future<void> _pending = Future.value();

  static void _ensureSchema(Database db) {
    db.execute(
      "CREATE VIRTUAL TABLE IF NOT EXISTS notes_fts USING fts5(path, title, body, kind UNINDEXED, tokenize = 'unicode61', prefix = '2 3')",
    );
    db.execute('CREATE TABLE IF NOT EXISTS notes_fts_state (path TEXT PRIMARY KEY, hash TEXT)');
  }

  /// Brings the index up to date with [ws]. Calls are queued; the returned future completes when this one is applied.
  Future<void> sync(Workspace ws) {
    final notes = ws.notes;
    final first = identical(_indexed, const <String, Note>{});
    final rows = <SearchRow>[
      for (final MapEntry(key: path, value: n) in notes.entries)
        if (_searchable(n.kind) && !identical(_indexed[path], n)) _row(n),
    ];
    final removed = [
      for (final path in _indexed.keys)
        if (!notes.containsKey(path)) path,
    ];
    _indexed = notes;
    final cache = cachePath;
    return _pending = _pending
        .then((_) => _applyInIsolate(cache, rows, removed, first))
        .then(
          (_) {},
          onError: (Object e) {
            // Never left half done: the next sync sends every note again and catches up.
            _indexed = const {};
            debugPrint('search index: $e (it catches up on the next change)');
          },
        );
  }

  // Static, so the isolate's closure captures only its arguments (never this index or its pending future).
  static Future<int> _applyInIsolate(String cache, List<SearchRow> rows, List<String> removed, bool prune) =>
      Isolate.run(() => _apply(cache, rows, removed, prune: prune));

  static bool _searchable(NoteKind k) => k != NoteKind.template && k != NoteKind.board;

  /// The body without frontmatter, H1 and header line: they repeat the title and properties, and the header line's
  /// milestone link would make every issue match its milestone's name.
  static SearchRow _row(Note n) => (
    path: n.path,
    kind: n.kind.name,
    title: n.string('title') ?? n.h1 ?? n.path.split('/').last.replaceFirst(RegExp(r'\.md$'), ''),
    text: n.text,
    start: n.frontmatterEnd == null ? 0 : n.frontmatterEnd! + 1,
    skip: [?n.h1Line, ?n.headerLine?.line],
  );

  static String _body(SearchRow r) {
    final lines = r.text.split('\n');
    return [
      for (var k = r.start; k < lines.length; k++)
        if (!r.skip.contains(k)) lines[k],
    ].join('\n');
  }

  /// Writes [rows] whose text changed, drops [removed]; with [prune], also drops indexed paths not in [rows] (a
  /// first sync after start-up sends every note, so anything else is gone).
  static int _apply(String cachePath, List<SearchRow> rows, List<String> removed, {required bool prune}) {
    final db = sqlite3.open(cachePath);
    try {
      db.execute(cacheBusyTimeout);
      _ensureSchema(db);
      // The write lock first, then the read: a read followed by a write could find another writer committed in
      // between, which SQLite refuses at once (SQLITE_BUSY_SNAPSHOT) rather than waiting.
      db.execute('BEGIN IMMEDIATE');
      final known = {
        for (final r in db.select('SELECT path, hash FROM notes_fts_state')) r['path'] as String: r['hash'] as String,
      };
      final gone = [
        ...removed,
        if (prune) ...known.keys.toSet().difference({for (final r in rows) r.path}),
      ];
      var written = 0;
      final del = db.prepare('DELETE FROM notes_fts WHERE path = ?');
      final delState = db.prepare('DELETE FROM notes_fts_state WHERE path = ?');
      final put = db.prepare('INSERT INTO notes_fts (path, title, body, kind) VALUES (?, ?, ?, ?)');
      final putState = db.prepare('INSERT OR REPLACE INTO notes_fts_state VALUES (?, ?)');
      for (final path in gone) {
        del.execute([path]);
        delState.execute([path]);
      }
      for (final r in rows) {
        final body = _body(r);
        final hash = sha1.convert(utf8.encode('${r.kind}\u0000${r.title}\u0000$body')).toString();
        if (known[r.path] == hash) continue;
        del.execute([r.path]);
        put.execute([r.path, r.title, body, r.kind]);
        putState.execute([r.path, hash]);
        written++;
      }
      for (final s in [del, delState, put, putState]) {
        s.close();
      }
      db.execute('COMMIT');
      return written;
    } finally {
      db.close();
    }
  }

  /// Notes matching [text] (every word, as a prefix), best first.
  List<SearchHit> search(String text, {int limit = 60}) {
    final words = RegExp(r'[\p{L}\p{N}_]+', unicode: true).allMatches(text).map((m) => m[0]!).toList();
    if (words.isEmpty) return const [];
    final query = words.map((w) => '"${w.replaceAll('"', '""')}"*').join(' ');
    final rows = _db.select(
      "SELECT path, kind, title, snippet(notes_fts, 2, char(1), char(2), '…', 12) AS snip FROM notes_fts "
      'WHERE notes_fts MATCH ? ORDER BY bm25(notes_fts, 2.0, 8.0, 1.0) LIMIT ?',
      [query, limit],
    );
    return [
      for (final r in rows)
        SearchHit(
          r['path'] as String,
          NoteKind.values.asNameMap()[r['kind']] ?? NoteKind.document,
          r['title'] as String,
          (r['snip'] as String).replaceAll(RegExp(r'\s+'), ' ').trim(),
        ),
    ];
  }

  /// Closes the connection (after queued syncs finish).
  Future<void> close() async {
    await _pending;
    _db.close();
  }
}
