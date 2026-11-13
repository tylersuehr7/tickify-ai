import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// One kept version of a note: its [text] as it was until [at], when it was replaced, and whether this app replaced
/// it ([mine]) or something else did (an agent, Obsidian, the CLI).
class NoteVersion {
  /// Creates a version.
  const NoteVersion(this.at, this.mine, this.file);

  /// When it was replaced.
  final DateTime at;

  /// Whether this app's edit replaced it.
  final bool mine;

  /// Where it is kept.
  final String file;

  /// The note's text at the time.
  String get text => File(file).readAsStringSync();
}

/// Earlier versions of a workspace's notes, kept in the app's support folder (never in the workspace): one folder per
/// note, one file per version. Changes from outside the app are always kept; this app's own are kept once per editing
/// session ([sessionGap] apart), so typing does not flood the history. At most [limit] versions per note.
class NoteHistory {
  /// The history in [dir].
  NoteHistory(this.dir, {this.limit = 100, this.sessionGap = const Duration(minutes: 5)});

  /// Where the versions are kept.
  final String dir;

  /// How many versions a note keeps.
  final int limit;

  /// How far apart this app's own versions of a note are at least.
  final Duration sessionGap;

  final _lastMine = <String, DateTime>{};

  String _folder(String path) => p.join(dir, sha1.convert(utf8.encode(path)).toString());

  /// Keeps [previous], the text of the note at [path] until [at], when this app ([mine]) or something else replaced
  /// it.
  void record(String path, String previous, {required DateTime at, required bool mine}) {
    if (mine) {
      final last = _lastMine[path];
      if (last != null && at.difference(last).abs() < sessionGap) return;
      _lastMine[path] = at;
    }
    final folder = Directory(_folder(path))..createSync(recursive: true);
    final name = File(p.join(folder.path, 'path'));
    if (!name.existsSync()) name.writeAsStringSync(path);
    var stamp = at.toUtc().microsecondsSinceEpoch;
    File file() => File(p.join(folder.path, '$stamp-${mine ? 'app' : 'disk'}.md'));
    while (file().existsSync() || File(p.join(folder.path, '$stamp-${mine ? 'disk' : 'app'}.md')).existsSync()) {
      stamp++; // two versions in the same microsecond (a fixed test clock): both kept, in order
    }
    file().writeAsStringSync(previous);
    final all = _files(folder.path);
    for (final old in all.skip(limit)) {
      old.deleteSync();
    }
  }

  /// The note at [from] is now at [to] (renamed or moved): its versions go with it, joining any [to] already had.
  void move(String from, String to) {
    if (from == to) return;
    final src = Directory(_folder(from));
    if (!src.existsSync()) return;
    final dst = Directory(_folder(to));
    if (!dst.existsSync()) {
      src.renameSync(dst.path);
    } else {
      for (final f in src.listSync().whereType<File>().where((f) => f.path.endsWith('.md'))) {
        f.renameSync(p.join(dst.path, p.basename(f.path)));
      }
      src.deleteSync(recursive: true);
    }
    File(p.join(dst.path, 'path')).writeAsStringSync(to);
    final last = _lastMine.remove(from);
    if (last != null) _lastMine[to] = last;
  }

  /// The kept versions of the note at [path], newest first.
  List<NoteVersion> versions(String path) {
    final folder = _folder(path);
    if (!Directory(folder).existsSync()) return const [];
    return [
      for (final f in _files(folder))
        if (RegExp(r'^(\d+)-(app|disk)\.md$').firstMatch(p.basename(f.path)) case final m?)
          NoteVersion(
            DateTime.fromMicrosecondsSinceEpoch(int.parse(m[1]!), isUtc: true).toLocal(),
            m[2] == 'app',
            f.path,
          ),
    ];
  }

  /// The version files in [folder], newest first.
  static List<File> _files(String folder) {
    final files = Directory(folder).listSync().whereType<File>().where((f) => f.path.endsWith('.md')).toList();
    int stamp(File f) => int.tryParse(p.basename(f.path).split('-').first) ?? 0;
    return files..sort((x, y) => stamp(y).compareTo(stamp(x)));
  }
}
