/// The documents a Library lists: each one's name, status, version and dates.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';

/// A document in a list: its note, name, status and version (F-34, F-35), dates, and the path below its group's
/// folder.
typedef DocEntry = ({
  Note note,
  String name,
  String? status,
  bool isFinal, // its status is final: read-only (F-34)
  String? version, // F-35
  String? supersededBy, // the newer version's number, when one supersedes it
  String subfolder,
  DateTime? created,
  DateTime? updated,
});

/// The documents (kind `document`) under [folder], by folder then name. A document's name is its file's (its heading
/// follows it: renaming one renames the other). Dates come from the frontmatter (`created`, `updated`) when it has
/// them, else from the file in [root]: modified, and created (the file's birth time), never later than [now] (a
/// clock a little behind the file system's, or a fixed one in tests).
List<DocEntry> documentsIn(Workspace ws, String folder, {String? root, DateTime? now}) => _entries(
  ws,
  [
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.document && n.path.startsWith('$folder/')) n,
  ],
  (_) => folder,
  root: root,
  now: now,
);

/// The documents of every library (the workspace's, each pod's, each project's), as [documentsIn] gives one's: each
/// one's folder is the path below its own library.
List<DocEntry> libraryDocuments(Workspace ws, {String? root, DateTime? now}) => _entries(
  ws,
  [
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.document && isLibraryPath(n.path)) n,
  ],
  (n) => libraryRootOf(n.path)!,
  root: root,
  now: now,
);

List<DocEntry> _entries(
  Workspace ws,
  List<Note> notes,
  String Function(Note) folderOf, {
  required String? root,
  required DateTime? now,
}) {
  DateTime? atMost(DateTime? d) => d == null || now == null || !d.isAfter(now) ? d : now;
  final births = root == null
      ? const <String, DateTime>{}
      : fileBirthTimes([
          for (final n in notes)
            if (n.string('created') == null) p.join(root, n.path),
        ]);
  final out = <DocEntry>[];
  final superseded = supersededDocuments(ws);
  for (final n in notes) {
    final below = p.posix.dirname(n.path.substring(folderOf(n).length + 1));
    final abs = root == null ? null : p.join(root, n.path);
    DateTime? modified;
    if (abs != null && n.string('updated') == null) {
      try {
        modified = File(abs).statSync().modified;
      } on Object {
        modified = null;
      }
    }
    final workflow = documentWorkflow(ws, n);
    out.add((
      note: n,
      name: p.posix.basenameWithoutExtension(n.path),
      status: workflow == null ? null : documentStatus(workflow, n),
      isFinal: workflow != null && workflow.finalStatuses.contains(documentStatus(workflow, n)),
      version: workflow == null ? null : documentVersion(n),
      supersededBy: switch (superseded[n.path]) {
        final newer? => documentVersion(newer),
        null => null,
      },
      subfolder: below == '.' ? '' : below,
      created: parseDate(n.string('created')) ?? atMost(abs == null ? null : births[abs]),
      updated: parseDate(n.string('updated')) ?? atMost(modified),
    ));
  }
  out.sort((a, b) {
    final c = a.subfolder.compareTo(b.subfolder);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

final _births = <String, DateTime?>{};

/// When each file was created (macOS keeps a birth time; `dart:io` does not expose it, so one `stat -f %B` call
/// reads them all). Remembered per path: a file's birth time does not change.
Map<String, DateTime> fileBirthTimes(List<String> paths) {
  final missing = [
    for (final path in paths)
      if (!_births.containsKey(path)) path,
  ];
  if (missing.isNotEmpty && Platform.isMacOS) {
    try {
      final r = Process.runSync('stat', ['-f', '%B', ...missing]);
      final lines = '${r.stdout}'.trim().split('\n');
      for (final (k, path) in missing.indexed) {
        final secs = k < lines.length ? int.tryParse(lines[k].trim()) : null;
        _births[path] = secs == null || secs <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(secs * 1000);
      }
    } on Object {
      for (final path in missing) {
        _births[path] = null;
      }
    }
  }
  return {for (final path in paths) path: ?_births[path]};
}
