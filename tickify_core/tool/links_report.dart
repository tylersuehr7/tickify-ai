// Resolves every wikilink in a workspace and prints the ones that don't resolve to exactly one file.
//   dart run tool/links_report.dart <folder>
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args.single);
  final entries = await fs.list();
  final notes = [
    for (final e in entries)
      if (e.path.endsWith('.md')) parseNote(e.path, (await fs.read(e.path))!),
  ];
  final resolver = LinkResolver.fromNotes(notes, entries.map((e) => e.path).where((p) => !p.endsWith('.md')));
  var total = 0, resolved = 0;
  final other = <String>[];
  for (final n in notes.where((n) => n.kind != NoteKind.template)) {
    for (final l in linksIn(n.text)) {
      total++;
      final r = resolver.resolve(l.target);
      if (r is Resolved && !r.caseInsensitive) {
        resolved++;
      } else {
        other.add('${n.path}: $l → $r');
      }
    }
  }
  stdout.writeln('${notes.length} notes, $total links, $resolved resolved, ${other.length} other');
  other.forEach(stdout.writeln);
}
