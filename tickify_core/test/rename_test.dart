import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
const lead = Human('Tyler');

/// For every note (by its path after [moves]), what each link points at: an issue ID, or a path.
Map<String, List<String>> targets(Workspace ws, [Map<String, String> moves = const {}]) {
  final byPath = {for (final i in ws.issues.values) i.path: i.id};
  return {
    for (final n in ws.notes.values.where((n) => n.kind != NoteKind.template))
      (moves[n.path] ?? n.path): [
        for (final l in linksIn(n.text))
          switch (ws.resolver.resolve(l.target)) {
            Resolved(:final path) => byPath[path] ?? path,
            final other => '$other',
          },
      ],
  };
}

void main() {
  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  late Map<String, String> files;
  late Workspace ws;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    ws = buildWorkspace(files);
  });

  /// Every other note's links still point at the same things. With [exceptMoved], the moved issue's own links are
  /// left out: a move clears or sets its milestone and parent on purpose (F-10).
  void expectLinksKept(Edit edit, String label, {bool exceptMoved = false}) {
    final r = plan(ws, edit, lead, clock);
    expect(r, isA<Planned>(), reason: '$label: ${r is Rejected ? r.problem : ''}');
    final p = (r as Planned).plan;
    final moves = {for (final c in p.changes.whereType<Move>()) c.from: c.path};
    final after = buildWorkspace(applyInMemory(files, p.changes));
    final want = targets(ws, moves), got = targets(after);
    if (exceptMoved) {
      for (final to in moves.values) {
        want.remove(to);
        got.remove(to);
      }
    }
    expect(got, want, reason: label);
  }

  test('renaming any issue keeps every link pointing at the same issue', () {
    for (final i in ws.issues.values) {
      expectLinksKept(SetTitle(i.id, '${i.title} renamed'), 'rename ${i.id}');
    }
  });

  test('moving any issue (to Triage, or to another project) keeps every link pointing at the same issue', () {
    for (final i in ws.issues.values.where((i) => i.podKey == 'ORB' && i.type != IssueType.epic)) {
      expectLinksKept(MoveIssue(i.id), 'triage ${i.id}', exceptMoved: true);
      final other = i.projectId == 'P-ORB-002' ? 'P-ORB-001' : 'P-ORB-002';
      expectLinksKept(MoveIssue(i.id, toProject: other, milestone: 'M1'), 'move ${i.id} to $other', exceptMoved: true);
    }
  });

  test('a case-only rename works on the real disk (APFS), and its inverse restores the original name', () async {
    final dir = Directory.systemTemp.createTempSync('tks_case_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final e in files.entries) {
      File('${dir.path}/${e.key}')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final fs = LocalFs(dir.path);
    Future<void> applyToDisk(List<FileChange> changes) async {
      for (final c in changes) {
        switch (c) {
          case Patch(:final path, :final baseHash, :final text):
            expect(await fs.writeAtomic(path, text, baseHash: baseHash), isA<Written>());
          case Move(:final from, :final path):
            await fs.move(from, path);
          case Create(:final path, :final text):
            expect(await fs.createExclusive(path, text), isTrue);
          case Delete(:final path, :final baseHash):
            expect(await fs.delete(path, baseHash: baseHash), isA<Written>());
          case MakeFolder() || RemoveFolder() || MoveFolder():
            fail('a rename touches no folder');
        }
      }
    }

    // A document's file is its name (F-36), so renaming one is what renames a file; an issue's file never moves.
    const oldName = 'Vision.md', newName = 'VISION.md';
    final p = (plan(ws, const RenameDocument('Pods/ORB/Library/Vision.md', 'VISION'), lead, clock) as Planned).plan;
    await applyToDisk(p.changes);
    final issues = Directory('${dir.path}/Pods/ORB/Library');
    List<String> names() => issues.listSync().map((e) => e.path.split('/').last).toList();
    expect(names(), contains(newName));
    expect(names(), isNot(contains(oldName)));
    await applyToDisk(p.inverse.changes);
    expect(names(), contains(oldName));
    expect(names(), isNot(contains(newName)));
    final now = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    expect(now, files);
  });
}
