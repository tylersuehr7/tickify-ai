import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/note_history.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// Earlier versions of notes: kept on every change from outside, once per editing session for this app's own, and
/// put back as one undoable edit.
void main() {
  final opened = Opened();
  tearDown(opened.dispose);
  const path = 'Pods/ORB/Library/Vision.md';
  final t0 = DateTime.parse('2026-11-12T09:00:00Z');

  test('this app\'s edits keep the text before each editing session; a change from outside is always kept', () async {
    final (:repository, nav: _, :ws) = await opened.fixture();
    final original = repository.workspace!.notes[path]!.text;
    Future<void> write(String body, DateTime at) async {
      repository.clock = Clock.fixed(at);
      final r = await repository.apply(WriteBody(path, body, baseHash: repository.workspace!.notes[path]!.hash));
      expect(r, isA<Applied>());
    }

    await write('\n# Vision\n\nFirst.\n', t0);
    await write('\n# Vision\n\nFirst, second.\n', t0.add(const Duration(minutes: 2))); // same session
    final afterSession = repository.workspace!.notes[path]!.text;
    await write('\n# Vision\n\nLater.\n', t0.add(const Duration(minutes: 30))); // a new session
    var versions = repository.noteHistory!.versions(path);
    expect(versions.map((v) => v.mine), [true, true]);
    expect(versions.last.text, original); // before the first session
    expect(versions.first.text, afterSession); // before the second

    // An agent rewrites the file; the watcher brings it in.
    final mine = repository.workspace!.notes[path]!.text;
    repository.replace(repository.workspace!.withText(path, '${mine}From an agent.\n'));
    versions = repository.noteHistory!.versions(path);
    expect(versions.first.mine, isFalse);
    expect(versions.first.text, mine);
    expect(ws, isNotEmpty);
  });

  test('restoring a version writes its body back as one edit; undo takes it back', () async {
    final (:repository, nav: _, :ws) = await opened.fixture();
    final original = repository.workspace!.notes[path]!.text;
    repository.clock = Clock.fixed(t0);
    await repository.apply(
      WriteBody(path, '\n# Vision\n\nRewritten.\n', baseHash: repository.workspace!.notes[path]!.hash),
    );
    final version = repository.noteHistory!.versions(path).single;
    expect(await repository.restoreVersion(path, version.text), isA<Applied>());
    expect(File('$ws/$path').readAsStringSync(), original);
    await repository.undo();
    expect(File('$ws/$path').readAsStringSync(), contains('Rewritten.'));
  });

  test('a renamed or moved note keeps its history, and leaves no version behind for the old name', () async {
    final (:repository, nav: _, ws: _) = await opened.fixture();
    repository.clock = Clock.fixed(t0);
    await repository.apply(const CreateFolder(libraryFolder, 'Notes'));
    await repository.apply(const CreateDocument('Library/Notes', 'Plan'));
    const plan = 'Library/Notes/Plan.md';
    await repository.apply(WriteBody(plan, '\n# Plan\n\nEdited.\n', baseHash: repository.workspace!.notes[plan]!.hash));
    expect(repository.noteHistory!.versions(plan), hasLength(1));
    await repository.apply(const RenameDocument(plan, 'Roadmap'));
    const roadmap = 'Library/Notes/Roadmap.md';
    expect(repository.noteHistory!.versions(plan), isEmpty);
    expect(repository.noteHistory!.versions(roadmap), hasLength(1)); // no extra version for the rename itself
    await repository.apply(const RenameFolder('Library/Notes', 'Plans'));
    expect(repository.noteHistory!.versions('Library/Plans/Roadmap.md'), hasLength(1));
    await repository.undo(); // the folder's name back: the history follows again
    expect(repository.noteHistory!.versions(roadmap), hasLength(1));
  });

  test('moved or renamed outside the app (the CLI, Finder), a note still keeps its history', () async {
    final (:repository, nav: _, ws: _) = await opened.fixture();
    repository.clock = Clock.fixed(t0);
    final issue = repository.workspace!.issue('ORB-008')!;
    final from = issue.path;
    final before = repository.workspace!.notes[from]!.text;

    // An agent edits it, then moves it to another project (`tickify move ORB-008 --project P-ORB-002`): the file
    // moves and its milestone lines change, in one batch from the watcher. Same issue ID: the same note. (A new
    // title moves nothing in format 2: it is one edit to the one file.)
    repository.replace(repository.workspace!.withText(from, '$before\nMore.\n'));
    expect(repository.noteHistory!.versions(from), hasLength(1));
    final to = from.replaceFirst('P-ORB-001', 'P-ORB-002');
    expect(to, isNot(from));
    final movedText = repository.workspace!.notes[from]!.text
        .replaceFirst(RegExp(r'^milestone: .*$', multiLine: true), 'milestone:')
        .replaceFirst(RegExp(r'^updated: .*$', multiLine: true), 'updated: 2026-11-12');
    expect(movedText, isNot(repository.workspace!.notes[from]!.text));
    repository.replace(repository.workspace!.withText(from, null).withText(to, movedText));
    expect(repository.noteHistory!.versions(from), isEmpty);
    final versions = repository.noteHistory!.versions(to);
    expect(versions.map((v) => v.text), ['$before\nMore.\n', before]); // the text before the move, then before that

    // Moved in Finder: the delete and the create come in separate batches, the text unchanged.
    const doc = 'Pods/ORB/Library/Vision.md', moved = 'Pods/ORB/Library/Old/Vision.md';
    final vision = repository.workspace!.notes[doc]!.text;
    repository.replace(repository.workspace!.withText(doc, '${vision}Edited.\n'));
    final edited = repository.workspace!.notes[doc]!.text;
    repository.replace(repository.workspace!.withText(doc, null));
    repository.replace(repository.workspace!.withText(moved, edited));
    expect(repository.noteHistory!.versions(doc), isEmpty);
    expect(repository.noteHistory!.versions(moved).map((v) => v.text), [edited, vision]);

    // Moved to another pod (`tickify move`): a new ID, the old one in its aliases.
    final har = repository.workspace!.notes[to]!.text.replaceFirst('id: ORB-008', 'id: HAR-020\naliases:\n  - ORB-008');
    const harPath = 'Pods/HAR/Issues/HAR-020.md';
    repository.replace(repository.workspace!.withText(to, null).withText(harPath, har));
    expect(repository.noteHistory!.versions(harPath), hasLength(3));

    // A note deleted and an unrelated one made are not a rename.
    const gone = 'Library/Gone.md', other = 'Library/Other.md';
    repository.replace(repository.workspace!.withText(gone, '# Gone\n'));
    repository.replace(repository.workspace!.withText(gone, null).withText(other, '# Something else\n'));
    expect(repository.noteHistory!.versions(gone), hasLength(1)); // its last text, kept where it was
    expect(repository.noteHistory!.versions(other), isEmpty);
  });

  test('a note keeps at most its limit of versions, the newest', () {
    final dir = opened.temp(Directory.systemTemp.createTempSync('tks_history_').path);
    final h = NoteHistory(dir, limit: 3);
    for (var k = 0; k < 5; k++) {
      h.record('a.md', 'v$k', at: t0.add(Duration(minutes: k)), mine: false);
    }
    expect(h.versions('a.md').map((v) => v.text), ['v4', 'v3', 'v2']);
    expect(h.versions('other.md'), isEmpty);
  });
}
