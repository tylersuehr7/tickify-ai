import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

void main() {
  editGoldens('creates');

  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  test('next free IDs match EXPECTED (ORB-020 survives as an alias)', () {
    final ws = buildWorkspace(files);
    expect((nextIssueId(ws, 'ORB'), nextIssueId(ws, 'HAR')), ('ORB-021', 'HAR-011'));
  });

  test('a created issue lints clean', () {
    final ws = buildWorkspace(files);
    final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
    for (final edit in [
      const CreateIssue('ORB', 'Undo stack', project: 'P-ORB-001', fields: {'milestone': 'M1', 'parent': 'ORB-010'}),
      const CreateIssue('ORB', 'Idea: offline sync'),
      const CreateIssue('HAR', 'Queue filters', project: 'P-HAR-001', fields: {'milestone': 'M2', 'parent': 'HAR-006'}),
    ]) {
      final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
      final after = buildWorkspace(applyInMemory(files, p.changes));
      final created = p.changes.single.path;
      expect(lint(after, now: clock.now()).where((x) => x.path == created).map((x) => '$x'), isEmpty);
    }
  });

  test('criteria in the template are examples: a new issue starts with none (F-8)', () {
    const t = '.templates/Issue.md';
    final withExamples = files[t]!.replaceFirst(
      '## Acceptance criteria\n',
      '## Acceptance criteria\n- [ ] Observable, testable statements.\n- [x] Another example\n  continued.\n',
    );
    final ws = buildWorkspace({...files, t: withExamples});
    expect(parseNote(t, withExamples).criteria.length, 2);
    final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
    final p = (plan(
      ws,
      const CreateIssue('ORB', 'Fresh', project: 'P-ORB-001', fields: {'milestone': 'M1'}),
      const Human('Tyler'),
      clock,
    ) as Planned).plan;
    final created = parseNote(p.changes.single.path, (p.changes.single as Create).text);
    expect(created.criteria, isEmpty);
    expect(created.sections.map((s) => s.name), contains('Acceptance criteria'));
    expect((p.changes.single as Create).text, isNot(contains('example')));
  });

  test('8 processes creating 50 issues each: 400 files, 400 distinct IDs, no gaps', () async {
    final dir = Directory.systemTemp.createTempSync('tks_create_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final e in files.entries) {
      File('${dir.path}/${e.key}')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final sw = Stopwatch()..start();
    final runs = await Future.wait([
      for (var k = 0; k < 8; k++)
        Process.run(Platform.resolvedExecutable, ['run', 'test/support/create_writer.dart', dir.path, 'p$k', '50']),
    ]);
    for (final r in runs) {
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    }
    final triage = Directory('${dir.path}/Pods/ORB/Issues')
        .listSync()
        .map((e) => e.path.split('/').last)
        .where((n) => n.startsWith('ORB-') && n.endsWith('.md'))
        .map((n) => int.parse(n.substring(4, n.length - 3)))
        .where((n) => n > 20); // the fixture's own are ORB-018 and ORB-019
    final ids = triage.toList()..sort();
    // ignore: avoid_print
    print('creates: ${runs.map((r) => (r.stdout as String).trim()).join('; ')}; ${sw.elapsedMilliseconds} ms');
    expect(ids.length, 400);
    expect(ids.toSet().length, 400);
    expect(ids, [for (var n = 21; n < 421; n++) n]); // ORB-021 … ORB-420, no gaps
    final ws = await loadWorkspace(LocalFs(dir.path));
    expect(ws.problems.where((p) => p.code == 'issue-id-duplicate'), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
