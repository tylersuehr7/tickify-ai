/// Converting a format 1 workspace on disk (see `migrate.dart` for the conversion itself).
library;

import 'dart:io';

import 'io.dart';
import 'migrate.dart';

/// What [convertWorkspace] did (or, on a dry run, would do).
final class Conversion {
  /// Creates the result.
  const Conversion(this.root, this.migration);

  /// The converted workspace's folder.
  final String root;

  /// What moved, what changed, and the report.
  final Migration migration;
}

/// Reads the format 1 workspace at [root] and works out its conversion, changing nothing.
Migration planConversion(String root, {required DateTime now}) {
  final notes = <String, String>{}, others = <String>[], ignored = <String>[];
  final base = Directory(root);
  for (final f in base.listSync(recursive: true, followLinks: false).whereType<File>()) {
    final rel = f.path.substring(base.path.length + 1).split(Platform.pathSeparator).join('/');
    if (rel.startsWith('.git/')) continue;
    if (isExcludedPath(rel)) {
      ignored.add(rel);
    } else if (rel.endsWith('.md')) {
      notes[rel] = f.readAsStringSync();
    } else {
      others.add(rel);
    }
  }
  return migrateV1ToV2(notes, others, now: now, ignored: ignored);
}

/// Converts the format 1 workspace at [root] to format 2. With [to], the whole folder is copied there first and the
/// copy is converted, so the original stays as it was; without, [root] itself is converted. The workspace README is
/// written last: an interrupted conversion is still a format 1 workspace. Throws [MigrationError] when it can't be
/// converted (nothing is changed then), or when [to] already exists.
Conversion convertWorkspace(String root, {String? to, required DateTime now}) {
  final m = planConversion(root, now: now);
  final target = to ?? root;
  if (to != null) {
    if (FileSystemEntity.typeSync(to) != FileSystemEntityType.notFound) throw MigrationError('$to already exists');
    _copy(Directory(root), Directory(to));
  }
  File at(String rel) => File('$target/$rel');
  for (final e in m.moves.entries) {
    if (at(e.value).existsSync()) throw MigrationError('${e.value} is in the way of ${e.key}');
  }
  final left = <String>{};
  m.moves.forEach((from, dest) {
    at(dest).parent.createSync(recursive: true);
    at(from).renameSync(at(dest).path);
    left.add(at(from).parent.path);
  });
  for (final e in m.texts.entries.where((e) => e.key != 'README.md')) {
    at(e.key).writeAsStringSync(e.value, flush: true);
  }
  // Folders the moves emptied, deepest first, and their parents up to the workspace.
  final dirs = <String>{};
  for (var d in left) {
    while (d.length > target.length && d.startsWith(target)) {
      dirs.add(d);
      d = Directory(d).parent.path;
    }
  }
  for (final d in dirs.toList()..sort((a, b) => b.length.compareTo(a.length))) {
    final dir = Directory(d);
    if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
  }
  final readme = m.texts['README.md'];
  if (readme != null) at('README.md').writeAsStringSync(readme, flush: true);
  return Conversion(target, m);
}

void _copy(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final e in from.listSync(followLinks: false)) {
    final name = e.path.substring(e.parent.path.length + 1);
    if (e is Directory) {
      _copy(e, Directory('${to.path}/$name'));
    } else if (e is File) {
      e.copySync('${to.path}/$name');
    }
  }
}
