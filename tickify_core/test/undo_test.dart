import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
const lead = Human('Tyler');
const agent = Agent('claude', 's1');
const lintPath = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md';

void main() {
  group('merge3', () {
    List<String> l(String s) => s.isEmpty ? [] : s.split(' ');
    String? m(String base, String ours, String theirs) => switch (merge3(l(base), l(ours), l(theirs))) {
      Merged(:final lines) => lines.join(' '),
      MergeConflict(:final baseLine) => 'conflict@$baseLine',
    };

    test('changes to different lines merge, adjacent or not', () {
      expect(m('a b c d', 'a B c d', 'a b c D'), 'a B c D');
      expect(m('a b c d', 'a B c d', 'a b C d'), 'a B C d'); // adjacent replacements
      expect(m('a b c', 'a b', 'a b c d'), 'a b d'); // a deletion next to an append
      expect(m('a b c', 'x a b c', 'a b c y'), 'x a b c y');
    });

    test('identical changes merge; different changes to the same lines conflict', () {
      expect(m('a b c', 'a X c', 'a X c'), 'a X c');
      expect(m('a b c', 'a X c', 'a Y c'), 'conflict@1');
      expect(m('a b', 'a x b', 'a y b'), 'conflict@1'); // two insertions at one point
      expect(m('a b c', 'a c', 'a B c'), 'conflict@1'); // delete vs change
    });

    test('no changes on one side gives the other', () {
      expect(m('a b c', 'a b c', 'a Q c z'), 'a Q c z');
      expect(m('', '', 'x'), 'x');
    });
  });

  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  Future<Map<String, String>> snapshot(MemoryFs fs) async => {
    for (final e in await fs.list()) e.path: (await fs.read(e.path))!,
  };

  Map<String, String> written(Plan p) => {
    for (final c in p.changes)
      if (c case Patch(:final path, :final text) || Create(:final path, :final text)) path: text,
  };

  /// Applies [edit], then undoes it through planUndo after [meanwhile] (another writer), returning the undo result.
  Future<(ApplyResult, MemoryFs, Applied)> editThenUndo(
    Edit edit, {
    Future<void> Function(MemoryFs fs)? meanwhile,
  }) async {
    final fs = MemoryFs(files);
    final done = await apply(fs, buildWorkspace(files), edit, lead, clock: clock) as Applied;
    await meanwhile?.call(fs);
    final now = buildWorkspace(await snapshot(fs));
    final planned = planUndo(now, done.plan.inverse, written(done.plan), clock);
    if (planned is Rejected) return (planned as ApplyResult, fs, done);
    final r = await apply(fs, now, RestoreFiles((planned as Planned).plan.changes), lead, clock: clock);
    return (r, fs, done);
  }

  test('undo of an untouched edit restores every byte, including updated; its inverse redoes it exactly', () async {
    for (final edit in <Edit>[
      const SetProperty('ORB-007', 'status', 'In Progress'),
      const SetProperty('ORB-007', 'priority', 1),
      const AddToList('ORB-007', 'labels', 'docs'),
      const AppendLog('ORB-007', 'tests green'),
      const AddCriterion('ORB-007', 'docs updated'),
      const ToggleCriterion('ORB-007', 0, true),
      const SetTitle('ORB-007', 'Lint rules'),
      const CreateIssue('ORB', 'Fresh', project: 'P-ORB-001', fields: {'milestone': 'M1'}),
      const Batch([SetProperty('ORB-007', 'priority', 2), SetProperty('ORB-008', 'priority', 2)]),
    ]) {
      final (r, fs, done) = await editThenUndo(edit);
      expect(r, isA<Applied>(), reason: '$edit');
      expect(await snapshot(fs), files, reason: '$edit undo');
      // Redo: the undo's own inverse.
      final after = await snapshot(fs);
      final redo = await apply(fs, buildWorkspace(after), (r as Applied).plan.inverse, lead, clock: clock);
      expect(redo, isA<Applied>(), reason: '$edit redo');
      final expected = MemoryFs(files);
      await apply(expected, buildWorkspace(files), edit, lead, clock: clock);
      expect(await snapshot(fs), await snapshot(expected), reason: '$edit redo bytes');
      expect(done.plan.changes, isNotEmpty);
    }
  });

  test('undo after an agent changed something else merges: the edit goes, the agent\'s change stays', () async {
    final (r, fs, _) = await editThenUndo(
      const SetProperty('ORB-007', 'status', 'In Progress'),
      meanwhile: (fs) async {
        final ws = buildWorkspace(await snapshot(fs));
        await apply(fs, ws, const AppendLog('ORB-007', 'looked at it'), agent, clock: clock);
        await apply(
          fs,
          buildWorkspace(await snapshot(fs)),
          const SetProperty('ORB-007', 'priority', 1),
          agent,
          clock: clock,
        );
      },
    );
    expect(r, isA<Applied>());
    final n = parseNote(lintPath, (await fs.read(lintPath))!);
    expect(n.string('status'), parseNote(lintPath, files[lintPath]!).string('status'));
    expect(n.integer('priority'), 1);
    expect(n.headerLine!.priority, 'Urgent'); // the header line re-derived from the merged frontmatter
    expect(n.log.last.text, 'looked at it');
    expect(
      lint(
        buildWorkspace(await snapshot(fs)),
        now: DateTime.parse('2026-11-12T10:00:00-05:00'),
      ).where((p) => p.path == lintPath),
      isEmpty,
    );
  });

  test('undo after the same key changed is refused, naming the key and its value now', () async {
    final (r, fs, _) = await editThenUndo(
      const SetProperty('ORB-007', 'status', 'In Progress'),
      meanwhile: (fs) async => apply(
        fs,
        buildWorkspace(await snapshot(fs)),
        const SetProperty('ORB-007', 'status', 'Canceled'),
        agent,
        clock: clock,
      ),
    );
    expect(r, isA<Rejected>());
    expect((r as Rejected).problem.message, "can't undo: status changed since (now Canceled)");
    expect(parseNote(lintPath, (await fs.read(lintPath))!).string('status'), 'Canceled');
  });

  test('undo of a create after the new file changed is refused; of a document rename after it changed too', () async {
    var (r, _, _) = await editThenUndo(
      const CreateIssue('ORB', 'Fresh', project: 'P-ORB-001'),
      meanwhile: (fs) async =>
          apply(fs, buildWorkspace(await snapshot(fs)), const AppendLog('ORB-021', 'started'), agent, clock: clock),
    );
    expect((r as Rejected).problem.code, 'undo-changed');
    (r, _, _) = await editThenUndo(
      const RenameDocument('Pods/ORB/Library/Vision.md', 'North star'),
      meanwhile: (fs) async {
        final ws = buildWorkspace(await snapshot(fs));
        await apply(
          fs,
          ws,
          const WriteBody('Pods/ORB/Library/North star.md', '\n# North star\n\nMore.\n'),
          agent,
          clock: clock,
        );
      },
    );
    expect((r as Rejected).problem.code, 'undo-changed');
  });
}
