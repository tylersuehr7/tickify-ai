import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Authoring: teams, projects, documents and body edits (TAI app: New team / New project / Resources / editor).
void main() {
  editGoldens('authoring');

  final fixture = '${Directory.current.path}/../../fixtures/vault-v1';
  final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  Map<String, String> run(Edit edit) {
    final ws = buildWorkspace(files);
    final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
    return applyInMemory(files, p.changes);
  }

  List<String> problemsAt(Map<String, String> after, String prefix) => [
    for (final x in lint(buildWorkspace(after), now: clock.now()))
      if (x.path.startsWith(prefix)) '$x',
  ];

  test('a created team is a team, lints clean, and can take issues straight away', () {
    final after = run(const CreateTeam('NEB', 'Nebula'));
    final ws = buildWorkspace(after);
    expect(ws.teams['NEB']?.name, 'Nebula');
    expect(ws.teams['NEB']?.members, ['Tyler']); // the actor leads a team that names nobody
    expect(ws.teams['NEB']?.statuses, ['Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled']);
    expect(problemsAt(after, 'Nebula'), isEmpty);
    final p = plan(ws, const CreateIssue('NEB', 'First'), const Human('Tyler'), clock);
    expect(p, isA<Planned>());
    expect(((p as Planned).plan.changes.single as Create).path, startsWith('Nebula/Triage/NEB-001 '));
  });

  test('a created project is a project with a board and template, numbered after the team\'s last', () {
    final after = run(const CreateProject('ORB', 'Telemetry'));
    final ws = buildWorkspace(after);
    final p = ws.projects['P-ORB-003']!;
    expect((p.title, p.teamKey, p.status), ('Telemetry', 'ORB', 'Planning'));
    expect(p.template, isNotNull);
    expect(after.keys, contains('Orbit/Projects/P-ORB-003 Telemetry/Board.base'));
    expect(problemsAt(after, 'Orbit/Projects/P-ORB-003'), isEmpty);
    final issue = plan(ws, const CreateIssue('ORB', 'Wire it up', project: 'P-ORB-003'), const Human('Tyler'), clock);
    expect(issue, isA<Planned>(), reason: issue is Rejected ? '${issue.problem}' : null);
  });

  test('two projects planned in one batch get distinct numbers', () {
    final after = run(const Batch([CreateProject('ORB', 'A'), CreateProject('ORB', 'B')]));
    expect(buildWorkspace(after).projects.keys, containsAll(['P-ORB-003', 'P-ORB-004']));
  });

  test('a created document is indexed, never an issue, and found by its name', () {
    final after = run(const CreateDocument('Orbit/Resources', 'Launch notes'));
    final ws = buildWorkspace(after);
    expect(ws.notes['Orbit/Resources/Launch notes.md']?.kind, NoteKind.document);
    expect(ws.resolver.resolve('Launch notes'), isA<Resolved>());
  });

  test('WriteBody leaves every byte of the frontmatter alone, and keeps CRLF', () {
    const path = 'Orbit/Resources/Crlf.md';
    files = {...files, path: '---\r\ntitle: x\r\n---\r\n\r\n# Old\r\n'};
    final after = run(const WriteBody(path, '\n# New\n\nline\n'));
    expect(after[path], '---\r\ntitle: x\r\n---\r\n\r\n# New\r\n\r\nline\r\n');
  });

  test('WriteBody with the right base hash applies; its inverse restores the file', () {
    const path = 'Orbit/Resources/Vision.md';
    final ws = buildWorkspace(files);
    final edit = WriteBody(path, '\n# Vision\n\nEdited.\n', baseHash: ws.notes[path]!.hash);
    final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
    final after = applyInMemory(files, p.changes);
    expect(after[path], endsWith('Edited.\n'));
    expect(applyInMemory(after, p.inverse.changes)[path], files[path]);
  });

  test('a body round-trips: noteBodyText of the written file is what was written', () {
    const path = 'Orbit/Resources/Vision.md';
    final after = run(const WriteBody(path, '\nhello\n'));
    expect(noteBodyText(parseNote(path, after[path]!)), '\nhello\n');
  });
}
