import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

void main() {
  test('every vault-v1 note survives toJson → JSON text → fromJson unchanged', () async {
    final fs = LocalFs('${Directory.current.path}/../../fixtures/vault-v1');
    final paths = await fs.listPaths();
    final notes = <String, Note>{};
    for (final p in paths.where((p) => p.endsWith('.md'))) {
      final n = parseNote(p, (await fs.read(p))!);
      final back = Note.fromJson(jsonDecode(jsonEncode(n.toJson())) as Map<String, Object?>);
      expect(jsonEncode(back.toJson()), jsonEncode(n.toJson()), reason: p);
      expect(back.hash, n.hash);
      notes[p] = back;
    }
    // A workspace rebuilt from restored notes equals one built from the files.
    final rebuilt = Workspace.fromNotes(notes, paths.where((p) => !p.endsWith('.md')).toList());
    final direct = await loadWorkspace(fs);
    String summary(Workspace w) => [
      for (final i in w.issues.values.toList()..sort((a, b) => a.id.compareTo(b.id)))
        '${i.id} ${i.status} ${w.index.blocks(i.id)} ${w.index.children(i.id)} ${i.note.criteria.length}',
    ].join('\n');
    expect(summary(rebuilt), summary(direct));
    expect(lint(rebuilt, now: DateTime(2026, 11, 12)).length, lint(direct, now: DateTime(2026, 11, 12)).length);
  });
}
