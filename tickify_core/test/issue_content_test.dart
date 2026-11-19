import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// What an issue holds in version 2: a Description, optional sections that come and go, a person as `Human`, and
/// times on what is stamped (format/v2.md F-13, F-19, F-22, F-24).
void main() {
  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  final clock = Clock.fixed(DateTime.parse('2026-11-12T10:07:30-05:00'), offset: const Duration(hours: -5));
  const path = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md';
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  Map<String, String> run(Map<String, String> from, Edit edit, {Actor actor = const Human('Tyler')}) {
    final r = plan(buildWorkspace(from), edit, actor, clock);
    expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
    return applyInMemory(from, (r as Planned).plan.changes);
  }

  List<String> sections(Map<String, String> f) => parseNote(path, f[path]!).sections.map((s) => s.name).toList();

  test('optional sections are added in their place when first written, and go when emptied', () {
    expect(sections(files), ['Description', 'Scope', 'Notes', 'Acceptance criteria', 'Log']);
    var f = run(files, const SetSection('ORB-007', 'Open questions', 'Which rules are warnings?'));
    expect(sections(f), ['Description', 'Scope', 'Notes', 'Acceptance criteria', 'Open questions', 'Log']);
    f = run(f, const SetSection('ORB-007', 'Findings', '- Obsidian rewrites flow lists.\n'));
    expect(sections(f), ['Description', 'Scope', 'Notes', 'Acceptance criteria', 'Findings', 'Open questions', 'Log']);
    expect(
      f[path],
      contains('\n## Findings\n- Obsidian rewrites flow lists.\n\n## Open questions\nWhich rules are warnings?\n\n'),
    );
    expect(lint(buildWorkspace(f), now: clock.now()).where((p) => p.path == path), isEmpty);
    // Emptied, each goes, heading and all; the rest of the file is as it was but for `updated`.
    f = run(f, const SetSection('ORB-007', 'Findings', ''));
    f = run(f, const SetSection('ORB-007', 'Open questions', '  \n'));
    expect(sections(f), sections(files));
    expect(f[path]!.replaceFirst(RegExp(r'updated: .*'), ''), files[path]!.replaceFirst(RegExp(r'updated: .*'), ''));
    // The Description stays even when empty; a section that is not one of these is not made up.
    f = run(files, const SetSection('ORB-007', 'Description', ''));
    expect(sections(f), sections(files));
    expect(
      plan(buildWorkspace(files), const SetSection('ORB-007', 'Musings', 'x'), const Human('Tyler'), clock),
      isA<Rejected>(),
    );
    expect(optionalIssueSections, containsAll(['Acceptance criteria', 'Findings', 'Open questions', 'Scope']));
  });

  test('a note from before version 2 has its description under Why: read as it, renamed when written', () {
    final old = {...files, path: files[path]!.replaceFirst('## Description\n', '## Why\n')};
    final n = parseNote(path, old[path]!);
    expect(descriptionSection(n)?.name, 'Why');
    final f = run(old, const SetSection('ORB-007', 'Description', 'Because drift.'));
    expect(f[path], contains('\n## Description\nBecause drift.\n'));
    expect(f[path], isNot(contains('## Why')));
    expect(descriptionSection(parseNote(path, f[path]!))?.name, 'Description');
  });

  test('a new issue starts with a Description alone when the workspace has no template', () {
    final bare = {...files}..remove('.templates/Issue.md');
    final f = run(bare, const CreateIssue('ORB', 'Fresh'));
    final made = f.keys.firstWhere((k) => !bare.containsKey(k));
    final n = parseNote(made, f[made]!);
    expect(n.sections.map((s) => s.name), ['Description', 'Log']);
    expect((n.string('created'), n.string('updated')), ('2026-11-12T10:07:30-05:00', '2026-11-12T10:07:30-05:00'));
    expect(n.log.single.date, '2026-11-12');
    expect((n.log.single.time, n.log.single.author), ('10:07', 'Human'));
    expect(lint(buildWorkspace(f), now: clock.now()).where((p) => p.path == made), isEmpty);
  });

  test('an issue waits on Human or on nobody; a member\'s name means Human; an agent is refused', () {
    var f = run(files, const AddToList('ORB-007', 'waiting_on', 'Human'));
    expect(parseNote(path, f[path]!).list('waiting_on'), ['Human']);
    expect(buildWorkspace(f).issue('ORB-007')!.waitingOn, ['Human']);
    f = run(f, const RemoveFromList('ORB-007', 'waiting_on', 'Human'));
    expect(parseNote(path, f[path]!).list('waiting_on'), isEmpty);
    f = run(files, const AddToList('ORB-007', 'waiting_on', 'Sam')); // a member of Orbit
    expect(parseNote(path, f[path]!).list('waiting_on'), ['Human']);
    final refused = plan(
      buildWorkspace(files),
      const AddToList('ORB-007', 'waiting_on', 'claude'),
      const Human('Tyler'),
      clock,
    );
    expect((refused as Rejected).problem.code, 'waiting-on-unknown');
    // A name written before version 2 reads as Human, and is replaced by it when removed or added again.
    final named = {...files, path: files[path]!.replaceFirst('waiting_on: []', 'waiting_on:\n  - Sam')};
    expect(buildWorkspace(named).issue('ORB-007')!.waitingOn, ['Human']);
    f = run(named, const RemoveFromList('ORB-007', 'waiting_on', 'Human'));
    expect(parseNote(path, f[path]!).list('waiting_on'), isEmpty);
  });

  test('Log lines carry a time; a person is Human, an agent is agent with its session', () {
    var f = run(files, const AppendLog('ORB-007', 'looked at it'));
    expect(f[path], contains('\n- 2026-11-12 10:07 (Human): looked at it\n'));
    f = run(f, const AppendLog('ORB-007', 'ran the suite'), actor: const Agent('claude', 's1'));
    expect(f[path], contains('\n- 2026-11-12 10:07 (agent, session s1): ran the suite\n'));
    final ws = buildWorkspace(f);
    final log = ws.issue('ORB-007')!.note.log;
    expect(log.last.time, '10:07');
    expect(log.first.time, isNull); // written before times were kept: a date alone still reads
    expect(log.map((e) => logAuthor(ws, e)).toSet(), {'Human', 'agent'});
    expect(logAuthor(ws, const LogEntry('2026-11-01', 'Sam', null, 'x', 0)), 'Human'); // a member, from before
    expect(logAuthor(ws, const LogEntry('2026-11-01', 'claude', 's', 'x', 0)), 'claude');
    expect(lint(ws, now: clock.now()).where((p) => p.path == path), isEmpty);
  });
}
