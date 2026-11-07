// TAI-010 spike: rough parseNote + index + SQLite parse cache, shaped like TDP TD-3/TD-6/TD-12.
// Throwaway: enough fidelity to cost what the real thing will cost, no more.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:yaml/yaml.dart';

class Criterion {
  final bool checked;
  final String text;
  final int line;
  Criterion(this.checked, this.text, this.line);
  List<Object> toJson() => [checked, text, line];
  static Criterion fromJson(List<dynamic> j) => Criterion(j[0] as bool, j[1] as String, j[2] as int);
}

class LogEntry {
  final String date;
  final String? author, session;
  final String text;
  final int line;
  LogEntry(this.date, this.author, this.session, this.text, this.line);
  List<Object?> toJson() => [date, author, session, text, line];
  static LogEntry fromJson(List<dynamic> j) =>
      LogEntry(j[0] as String, j[1] as String?, j[2] as String?, j[3] as String, j[4] as int);
}

class Note {
  final String path, hash, kind; // kind: issue | milestone | readme | other
  final Map<String, Object?> fm;
  final String? h1, headerLine;
  final List<String> sections;
  final List<Criterion> criteria;
  final List<LogEntry> log;
  final List<String> problems;
  Note(this.path, this.hash, this.kind, this.fm, this.h1, this.headerLine, this.sections, this.criteria, this.log,
      this.problems);

  String? get id => fm['id'] as String?;
  String get status => (fm['status'] as String?) ?? '';
  String get title => (fm['title'] as String?) ?? '';
  List<String> list(String k) => ((fm[k] as List?) ?? const []).cast<String>();

  Map<String, Object?> toJson() => {
        'p': path, 'h': hash, 'k': kind, 'f': fm, 'h1': h1, 'hl': headerLine, 's': sections,
        'c': criteria.map((c) => c.toJson()).toList(), 'l': log.map((l) => l.toJson()).toList(), 'x': problems,
      };
  static Note fromJson(Map<String, dynamic> j) => Note(
      j['p'] as String, j['h'] as String, j['k'] as String, (j['f'] as Map).cast<String, Object?>(),
      j['h1'] as String?, j['hl'] as String?, (j['s'] as List).cast<String>(),
      (j['c'] as List).map((c) => Criterion.fromJson(c as List)).toList(),
      (j['l'] as List).map((l) => LogEntry.fromJson(l as List)).toList(), (j['x'] as List).cast<String>());
}

Object? plain(Object? y) {
  if (y is YamlMap) return {for (final e in y.entries) e.key.toString(): plain(e.value)};
  if (y is YamlList) return [for (final v in y) plain(v)];
  if (y is DateTime) return y.toIso8601String();
  return y;
}

final _log = RegExp(r'^- (\d{4}-\d{2}-\d{2})(?: \(([^,)]+)(?:, session ([^)]+))?\))?: (.*)$');

String kindOf(String path) {
  if (path.contains('/Issues/') || path.contains('/Triage/')) return 'issue';
  if (path.contains('/Milestones/')) return 'milestone';
  if (path.endsWith('README.md')) return 'readme';
  return 'other';
}

/// Pure; never throws. Problems are collected instead (TD-3).
Note parseNote(String path, String text, String hash) {
  final problems = <String>[];
  final lines = const LineSplitter().convert(text);
  var fm = <String, Object?>{};
  var bodyStart = 0;
  if (lines.isNotEmpty && lines[0] == '---') {
    final end = lines.indexOf('---', 1);
    if (end < 0) {
      problems.add('unterminated frontmatter');
    } else {
      try {
        final y = loadYaml(lines.sublist(1, end).join('\n'));
        if (y is YamlMap) fm = plain(y) as Map<String, Object?>;
      } catch (e) {
        problems.add('yaml: $e');
      }
      bodyStart = end + 1;
    }
  }
  String? h1, headerLine;
  final sections = <String>[];
  final criteria = <Criterion>[];
  final log = <LogEntry>[];
  var section = '';
  var fenced = false;
  for (var i = bodyStart; i < lines.length; i++) {
    final l = lines[i];
    if (l.startsWith('```')) {
      fenced = !fenced;
      continue;
    }
    if (fenced) continue;
    if (h1 == null && l.startsWith('# ')) {
      h1 = l.substring(2);
    } else if (l.startsWith('## ')) {
      section = l.substring(3);
      sections.add(section);
    } else if (headerLine == null && l.startsWith('**Milestone:**')) {
      headerLine = l;
    } else if ((section == 'Acceptance criteria' || section == 'Exit criteria') &&
        (l.startsWith('- [ ] ') || l.startsWith('- [x] '))) {
      criteria.add(Criterion(l[3] == 'x', l.substring(6), i));
    } else if (section == 'Log' && l.startsWith('- ')) {
      final m = _log.firstMatch(l);
      if (m == null) {
        problems.add('bad Log line $i');
      } else {
        log.add(LogEntry(m[1]!, m[2], m[3], m[4]!, i));
      }
    }
  }
  return Note(path, hash, kindOf(path), fm, h1, headerLine, sections, criteria, log, problems);
}

String hashBytes(List<int> b) => sha256.convert(b).toString();

class Index {
  final Map<String, Note> byId = {};
  final Map<String, List<String>> blocks = {}; // blocker id -> ids it blocks
  final Map<String, List<String>> children = {}; // epic id -> child ids
  Index(Iterable<Note> notes) {
    String linkId(String s) => s.replaceAll('[[', '').split(' ').first;
    for (final n in notes) {
      if (n.kind == 'issue' && n.id != null) byId[n.id!] = n;
    }
    for (final n in byId.values) {
      for (final b in n.list('blocked_by')) {
        blocks.putIfAbsent(linkId(b), () => []).add(n.id!);
      }
      final p = n.fm['parent'];
      if (p is String && p.isNotEmpty) children.putIfAbsent(linkId(p), () => []).add(n.id!);
    }
  }
}

class Loaded {
  final List<Note> notes;
  final Index index;
  final Map<String, double> ms;
  final int parsed, fromCache;
  Loaded(this.notes, this.index, this.ms, this.parsed, this.fromCache);
}

/// Opens a workspace: list + stat, then cached parse where (path, mtime, size) match, else read + hash + parse.
/// [cachePath] null = no cache (cold). Writes the cache back when [writeCache].
Loaded load(String root, {String? cachePath, bool writeCache = false}) {
  final ms = <String, double>{};
  final sw = Stopwatch()..start();
  double lap() {
    final t = sw.elapsedMicroseconds / 1000;
    sw.reset();
    return t;
  }

  final entries = <String, FileStat>{};
  for (final e in Directory(root).listSync(recursive: true, followLinks: false)) {
    final rel = e.path.substring(root.length + 1);
    if (rel.startsWith('.') || rel.contains('/.') || !rel.endsWith('.md')) continue;
    entries[rel] = e.statSync();
  }
  ms['list+stat'] = lap();

  Database? db;
  final cached = <String, (int, int, String)>{};
  if (cachePath != null) {
    db = sqlite3.open(cachePath);
    db.execute('CREATE TABLE IF NOT EXISTS notes (path TEXT PRIMARY KEY, mtime INTEGER, size INTEGER, hash TEXT, parsed TEXT)');
    for (final r in db.select('SELECT path, mtime, size, parsed FROM notes')) {
      cached[r['path'] as String] = (r['mtime'] as int, r['size'] as int, r['parsed'] as String);
    }
  }
  ms['cache read'] = lap();

  final notes = <Note>[];
  var parsed = 0, fromCache = 0;
  double readMs = 0, parseMs = 0, decodeMs = 0;
  final psw = Stopwatch();
  for (final e in entries.entries) {
    final mtime = e.value.modified.microsecondsSinceEpoch;
    final c = cached[e.key];
    if (c != null && c.$1 == mtime && c.$2 == e.value.size) {
      psw..reset()..start();
      notes.add(Note.fromJson(jsonDecode(c.$3) as Map<String, dynamic>));
      decodeMs += psw.elapsedMicroseconds / 1000;
      fromCache++;
    } else {
      psw..reset()..start();
      final bytes = File('$root/${e.key}').readAsBytesSync();
      final text = utf8.decode(bytes);
      final h = hashBytes(bytes);
      readMs += psw.elapsedMicroseconds / 1000;
      psw..reset()..start();
      notes.add(parseNote(e.key, text, h));
      parseMs += psw.elapsedMicroseconds / 1000;
      parsed++;
    }
  }
  lap();
  ms['read+hash'] = readMs;
  ms['parse'] = parseMs;
  ms['cache decode'] = decodeMs;

  final index = Index(notes);
  ms['index'] = lap();

  if (db != null && writeCache) {
    final stmt = db.prepare('INSERT OR REPLACE INTO notes VALUES (?, ?, ?, ?, ?)');
    db.execute('BEGIN');
    for (final n in notes) {
      final st = entries[n.path]!;
      stmt.execute([n.path, st.modified.microsecondsSinceEpoch, st.size, n.hash, jsonEncode(n.toJson())]);
    }
    db.execute('COMMIT');
    stmt.close();
  }
  db?.close();
  return Loaded(notes, index, ms, parsed, fromCache);
}
