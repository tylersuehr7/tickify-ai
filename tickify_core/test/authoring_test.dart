import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Authoring: teams, projects, documents and body edits (TAI app: New team / New project / Resources / editor).
void main() {
  editGoldens('authoring');

  final fixture = '${Directory.current.path}/../fixtures/vault-v1';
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
    expect(ws.teams['NEB']?.statuses, defaultTeamStatuses);
    expect(problemsAt(after, 'Nebula'), isEmpty);
    final p = plan(ws, const CreateIssue('NEB', 'First'), const Human('Tyler'), clock);
    expect(p, isA<Planned>());
    expect(((p as Planned).plan.changes.single as Create).path, startsWith('Nebula/Triage/NEB-001 '));
  });

  test('a created project is a project with a board and template, numbered after the team\'s last', () {
    final after = run(const CreateProject('ORB', 'Telemetry'));
    final ws = buildWorkspace(after);
    final p = ws.projects['P-ORB-003']!;
    expect((p.title, p.teamKey, p.status), ('Telemetry', 'ORB', 'Backlog'));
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
    final after = run(const CreateDocument('Orbit/_Library', 'Launch notes'));
    final ws = buildWorkspace(after);
    expect(ws.notes['Orbit/_Library/Launch notes.md']?.kind, NoteKind.document);
    expect(ws.resolver.resolve('Launch notes'), isA<Resolved>());
  });

  test('WriteBody leaves every byte of the frontmatter alone, and keeps CRLF', () {
    const path = 'Orbit/_Library/Crlf.md';
    files = {...files, path: '---\r\ntitle: x\r\n---\r\n\r\n# Old\r\n'};
    final after = run(const WriteBody(path, '\n# New\n\nline\n'));
    expect(after[path], '---\r\ntitle: x\r\n---\r\n\r\n# New\r\n\r\nline\r\n');
  });

  test('WriteBody with the right base hash applies; its inverse restores the file', () {
    const path = 'Orbit/_Library/Vision.md';
    final ws = buildWorkspace(files);
    final edit = WriteBody(path, '\n# Vision\n\nEdited.\n', baseHash: ws.notes[path]!.hash);
    final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
    final after = applyInMemory(files, p.changes);
    expect(after[path], endsWith('Edited.\n'));
    expect(applyInMemory(after, p.inverse.changes)[path], files[path]);
  });

  test('a body round-trips: noteBodyText of the written file is what was written', () {
    const path = 'Orbit/_Library/Vision.md';
    final after = run(const WriteBody(path, '\nhello\n'));
    expect(noteBodyText(parseNote(path, after[path]!)), '\nhello\n');
  });

  Set<String> problemKeys(Map<String, String> files) => {
    for (final x in lint(buildWorkspace(files), now: clock.now())) '${x.code} ${x.path}',
  };

  test('a created milestone is a milestone, numbered after the project\'s last, and lints clean', () {
    final before = problemKeys(files);
    final after = run(const CreateMilestone('P-ORB-001', 'Telemetry', targetDate: '2027-02-01'));
    final ws = buildWorkspace(after);
    final m = ws.projects['P-ORB-001']!.milestones['M2']!;
    expect((m.title, m.status), ('M2 Telemetry', 'Planned'));
    expect(m.note.string('target_date'), '2027-02-01');
    expect(problemKeys(after).difference(before), isEmpty);
    // Its Issues embed shows something: the board has its view (F-32), added after the others.
    final board = after['Orbit/Projects/P-ORB-001 Engine/Board.base']!;
    expect(board, startsWith(files['Orbit/Projects/P-ORB-001 Engine/Board.base']!));
    expect(board, contains('    name: M2\n'));
    expect(board, contains('        - milestone == "M2"\n'));
    // Issues can be put in it straight away.
    final p = plan(ws, const SetProperty('ORB-003', 'milestone', 'M2'), const Human('Tyler'), clock);
    expect(p, isA<Planned>(), reason: p is Rejected ? '${p.problem}' : null);
  });

  test('two milestones made in one batch each get a board view', () {
    final after = run(const Batch([CreateMilestone('P-ORB-001', 'A'), CreateMilestone('P-ORB-001', 'B')]));
    final board = after['Orbit/Projects/P-ORB-001 Engine/Board.base']!;
    expect(RegExp(r'name: M(\d)\n').allMatches(board).map((m) => m[1]), ['0', '1', '2', '3']);
  });

  test('renaming a milestone moves its file, retitles it and keeps every issue header and link pointing at it', () {
    final before = problemKeys(files);
    final after = run(const RenameMilestone('P-ORB-001', 'M1', 'Serializers'));
    final ws = buildWorkspace(after);
    const folder = 'Orbit/Projects/P-ORB-001 Engine/Milestones';
    expect(after.containsKey('$folder/M1 Writers.md'), isFalse);
    final m = ws.projects['P-ORB-001']!.milestones['M1']!;
    expect(m.title, 'M1 Serializers');
    expect(m.note.h1, 'M1 Serializers');
    expect(m.note.path, '$folder/M1 Serializers.md');
    expect(problemKeys(after).difference(before), isEmpty, reason: 'no new problems');
    // Issues of M1 point at the renamed file, and their headers still agree with their frontmatter.
    final inM1 = ws.issues.values.where((i) => i.projectId == 'P-ORB-001' && i.milestone == 'M1').toList();
    expect(inM1, isNotEmpty);
    for (final i in inM1) {
      expect(ws.notes[i.path]!.headerLine?.milestone, contains('M1 Serializers'), reason: i.id);
    }
  });

  test('a project\'s status is edited in its README and nothing else changes', () {
    final path = 'Orbit/Projects/P-ORB-002 Docs/README.md';
    final after = run(const SetProjectProperty('P-ORB-002', 'status', 'Live'));
    final was = files[path]!.split('\n'), now = after[path]!.split('\n');
    expect(now.length, was.length);
    final changed = [
      for (var k = 0; k < now.length; k++)
        if (now[k] != was[k]) now[k],
    ];
    expect(changed.first, 'status: Live');
    expect(changed.length, lessThanOrEqualTo(2)); // status, and `updated`
    expect(buildWorkspace(after).projects['P-ORB-002']!.status, 'Live');
  });

  test('a new project has no lead', () {
    final after = run(const CreateProject('ORB', 'Telemetry'));
    expect(after['Orbit/Projects/P-ORB-003 Telemetry/README.md'], isNot(contains('lead')));
  });

  group('InitWorkspace', () {
    Map<String, String> init(Map<String, String> files, {String title = 'Notes'}) {
      final ws = buildWorkspace(files);
      final r = plan(ws, InitWorkspace(title), const Human('Tyler'), clock);
      expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
      return applyInMemory(files, (r as Planned).plan.changes);
    }

    test('a folder without a README gets one, and becomes a writable workspace', () {
      final after = init({'Ideas/Plan.md': '# Plan\n'});
      final ws = buildWorkspace(after);
      expect(ws.info.writable, isTrue);
      expect(ws.info.title, 'Notes');
      expect(after['Ideas/Plan.md'], '# Plan\n'); // nothing else changes
      expect(after['README.md'], startsWith('---\ntype: workspace\ntitle: "Notes"\nformat: 1\n'));
    });

    test('a README without frontmatter keeps every line; the frontmatter goes on top', () {
      const readme = '# My vault\n\nThings I write.\n';
      final after = init({'README.md': readme});
      expect(after['README.md'], endsWith(readme));
      expect(buildWorkspace(after).info.writable, isTrue);
    });

    test('a README with other frontmatter gets type and format, its keys untouched', () {
      const readme = '---\ntags: [home]\n---\n\n# Home\n';
      final after = init({'README.md': readme});
      expect(after['README.md'], contains('tags: [home]'));
      expect(after['README.md'], endsWith('\n# Home\n'));
      expect(buildWorkspace(after).info.writable, isTrue);
    });

    test('a workspace README without a format gets one', () {
      final after = init({'README.md': '---\ntype: workspace\n---\n\n# W\n'});
      expect(buildWorkspace(after).info.writable, isTrue);
    });

    test('a newer format, or a README that is another kind of note, is refused', () {
      for (final (readme, code) in [
        ('---\ntype: workspace\nformat: 99\n---\n', 'format-newer'),
        ('---\ntype: team\nkey: AB\n---\n', 'not-convertible'),
      ]) {
        final r = plan(buildWorkspace({'README.md': readme}), const InitWorkspace('x'), const Human('Tyler'), clock);
        expect(r, isA<Rejected>().having((r) => r.problem.code, 'code', code), reason: readme);
      }
    });

    test('only folders that can be made workspaces say so', () {
      expect(buildWorkspace({'a.md': 'x'}).info.canInitialize, isTrue);
      expect(buildWorkspace({'README.md': '---\ntype: workspace\nformat: 99\n---\n'}).info.canInitialize, isFalse);
      expect(buildWorkspace(files).info.canInitialize, isFalse); // already one
    });
  });

  group('SetTeamList', () {
    test('a custom status can be renamed (its issues follow) and removed once nothing uses it', () {
      var current = run(
        const SetTeamList('ORB', 'statuses', ['Backlog', 'Todo', 'In Progress', 'QA', 'In Review', 'Done', 'Canceled']),
      );
      var ws = buildWorkspace(current);
      // Put an issue in QA, then rename QA → Testing: the issue follows.
      var p = (plan(ws, const SetProperty('ORB-003', 'status', 'QA'), const Human('Tyler'), clock) as Planned).plan;
      current = applyInMemory(current, p.changes);
      ws = buildWorkspace(current);
      p = (plan(
        ws,
        const SetTeamList(
          'ORB',
          'statuses',
          ['Backlog', 'Todo', 'In Progress', 'Testing', 'In Review', 'Done', 'Canceled'],
          renames: {'QA': 'Testing'},
        ),
        const Human('Tyler'),
        clock,
      ) as Planned).plan;
      current = applyInMemory(current, p.changes);
      ws = buildWorkspace(current);
      expect(ws.issue('ORB-003')!.status, 'Testing');
      expect(ws.teams['ORB']!.statuses, contains('Testing'));
      // In use: removing it is refused, naming how many issues.
      final refused = plan(ws, const SetTeamList('ORB', 'statuses', defaultTeamStatuses), const Human('Tyler'), clock);
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'status-in-use'));
      expect((refused as Rejected).problem.message, contains('1 issue'));
    });

    test('renaming a label renames it on every issue that has it; lint stays clean', () {
      final before = problemKeys(files);
      final after = run(const SetTeamList('ORB', 'labels', ['core', 'ui', 'docs'], renames: {'app': 'ui'}));
      final ws = buildWorkspace(after);
      expect(ws.issues.values.where((i) => i.labels.contains('app')), isEmpty);
      expect(ws.issues.values.where((i) => i.teamKey == 'ORB' && i.labels.contains('ui')), isNotEmpty);
      expect(problemKeys(after).difference(before), isEmpty);
    });
  });

  group('Triage', () {
    Map<String, String> withTriage(Map<String, String> files) => applyInMemory(
      files,
      (plan(
        buildWorkspace(files),
        const SetTeamList('ORB', 'statuses', defaultTeamStatuses),
        const Human('Tyler'),
        clock,
      ) as Planned).plan.changes,
    );

    test('new teams have a Triage status, first; it is built in', () {
      expect(defaultTeamStatuses.first, 'Triage');
      expect(builtinStatuses, contains('Triage'));
      final after = run(const CreateTeam('NEB', 'Nebula'));
      expect(buildWorkspace(after).teams['NEB']!.statuses.first, 'Triage');
    });

    test('a Triage issue starts in Triage (when the team has it) with no priority', () {
      final files2 = withTriage(files);
      final ws = buildWorkspace(files2);
      final p = (plan(ws, const CreateIssue('ORB', 'Crash on save'), const Human('Tyler'), clock) as Planned).plan;
      final n = parseNote(p.changes.single.path, (p.changes.single as Create).text);
      expect((n.string('status'), n.integer('priority')), ('Triage', 0));
      expect(n.headerLine?.raw, contains('**Priority:** None'));
      final after = buildWorkspace(applyInMemory(files2, p.changes));
      expect(lint(after, now: clock.now()).where((x) => x.path == p.changes.single.path), isEmpty);
    });

    test('a team without Triage: a Triage issue starts in Backlog, still with no priority', () {
      final p =
          (plan(buildWorkspace(files), const CreateIssue('ORB', 'Idea'), const Human('Tyler'), clock) as Planned).plan;
      final n = parseNote(p.changes.single.path, (p.changes.single as Create).text);
      expect((n.string('status'), n.integer('priority')), ('Backlog', 0));
    });

    test('a project issue keeps the template\'s priority', () {
      final p = (plan(
        buildWorkspace(files),
        const CreateIssue('ORB', 'Thing', project: 'P-ORB-001'),
        const Human('Tyler'),
        clock,
      ) as Planned).plan;
      expect(parseNote(p.changes.single.path, (p.changes.single as Create).text).integer('priority'), 3);
    });

    test('accepting a Triage issue into a project moves it out of the Triage status, to Backlog', () {
      final files2 = withTriage(files);
      var ws = buildWorkspace(files2);
      var p = (plan(ws, const CreateIssue('ORB', 'Crash on save'), const Human('Tyler'), clock) as Planned).plan;
      final files3 = applyInMemory(files2, p.changes);
      ws = buildWorkspace(files3);
      final id = p.changes.single.path.split('/').last.split(' ').first;
      p = (plan(ws, MoveIssue(id, toProject: 'P-ORB-001'), const Human('Tyler'), clock) as Planned).plan;
      ws = buildWorkspace(applyInMemory(files3, p.changes));
      expect((ws.issue(id)!.projectId, ws.issue(id)!.status), ('P-ORB-001', 'Backlog'));
    });
  });

  group('document dates', () {
    test('a new document carries created and updated', () {
      final after = run(const CreateDocument('Orbit/_Library', 'Launch notes'));
      final n = parseNote('Orbit/_Library/Launch notes.md', after['Orbit/_Library/Launch notes.md']!);
      expect((n.string('created'), n.string('updated')), ('2026-11-12', '2026-11-12'));
      expect(n.h1, 'Launch notes');
      expect(noteBodyText(n), '\n# Launch notes\n');
    });

    test('writing a body stamps updated when the note keeps one, and touches no other frontmatter byte', () {
      const path = 'Orbit/_Library/Dated.md';
      files = {...files, path: '---\naliases: [x]\ncreated: 2026-01-01\nupdated: 2026-01-02\n---\n\n# D\n'};
      final after = run(const WriteBody(path, '\n# D\n\nMore.\n'));
      expect(after[path], '---\naliases: [x]\ncreated: 2026-01-01\nupdated: 2026-11-12\n---\n\n# D\n\nMore.\n');
    });
  });

  group('templates', () {
    Map<String, String> apply(Map<String, String> files, Edit e) {
      final r = plan(buildWorkspace(files), e, const Human('Tyler'), clock);
      expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
      return applyInMemory(files, (r as Planned).plan.changes);
    }

    const tpl = 'Orbit/Templates/Documents/Design review.md';

    test(
      'a document template lives in the team\'s Templates/Documents, is a template (not a document), and is listed',
      () {
        final after = apply(files, const CreateTemplate('ORB', 'document', name: 'Design review'));
        final ws = buildWorkspace(after);
        expect(ws.notes[tpl]?.kind, NoteKind.template);
        expect(documentTemplates(ws, 'ORB').map((n) => n.path), [tpl]);
        expect(documentTemplates(ws, 'HAR'), isEmpty);
      },
    );

    test('a document made from a template gets its body, with placeholders filled and the title as its heading', () {
      var current = {
        ...files,
        tpl: '---\ntags: [template]\n---\n\n# {{title}}\n\nWritten {{date}} for {{team}}.\n\n## Decision\n',
      };
      current = apply(current, const CreateDocument('Orbit/_Library', 'Cache layer', template: tpl));
      expect(
        current['Orbit/_Library/Cache layer.md'],
        '---\nstatus: Draft\nversion: "1.0"\ncreated: 2026-11-12\nupdated: 2026-11-12\n---\n\n# Cache layer\n\nWritten 2026-11-12 for '
        'Orbit.\n\n## Decision\n',
      );
    });

    test('a template without a heading gets the title on top', () {
      final current = apply({
        ...files,
        tpl: 'Just notes.\n',
      }, const CreateDocument('Orbit/_Library', 'Raw', template: tpl));
      expect(current['Orbit/_Library/Raw.md'], endsWith('---\n\n# Raw\n\nJust notes.\n'));
    });

    test('a template that is not a template of the folder\'s team is refused', () {
      final r = plan(
        buildWorkspace(files),
        const CreateDocument('Orbit/_Library', 'X', template: 'Orbit/_Library/Vision.md'),
        const Human('Tyler'),
        clock,
      );
      expect(r, isA<Rejected>().having((r) => r.problem.code, 'code', 'not-template'));
    });

    test('a team\'s project template shapes each new project\'s README; without one the built-in is used', () {
      final builtIn = apply(files, const CreateProject('ORB', 'Plain'));
      final plain = builtIn['Orbit/Projects/P-ORB-003 Plain/README.md']!;
      // Its title stays the first heading; the brief's sections follow it.
      expect(plain, contains('# P-ORB-003 Plain\n\n# 👀 Background\n\n[Explain the purpose'));
      expect(plain, contains('# 📊 Success Metrics'));
      expect(plain, endsWith('# ⚖️ Open Decisions\n\n[Checklist of any open questions / decisions made.]\n'));
      var current = apply(files, const CreateTemplate('ORB', 'project'));
      expect(current['Orbit/Templates/Project.md'], contains('# 📊 Success Metrics')); // starts as the built-in
      current = {...current, 'Orbit/Templates/Project.md': '# {{id}} {{title}}\n\n## Bet\n\n## Appetite\n'};
      current = apply(current, const CreateProject('ORB', 'Search'));
      final readme = current['Orbit/Projects/P-ORB-003 Search/README.md']!;
      expect(readme, endsWith('---\n\n# P-ORB-003 Search\n\n## Bet\n\n## Appetite\n'));
      expect(readme, isNot(contains('Success metrics')));
      expect(problemKeys(current).where((p) => p.contains('P-ORB-003')), isEmpty);
    });

    test('a template can be edited (WriteBody), renamed and deleted; each undoes exactly', () {
      var current = apply(files, const CreateTemplate('ORB', 'document', name: 'Design review'));
      current = apply(current, const WriteBody(tpl, '\n# {{title}}\n\n## Options\n'));
      expect(current[tpl], endsWith('## Options\n'));
      final ws = buildWorkspace(current);
      final renamed = (plan(ws, const RenameTemplate(tpl, 'RFC'), const Human('Tyler'), clock) as Planned).plan;
      final afterRename = applyInMemory(current, renamed.changes);
      expect(afterRename.keys, contains('Orbit/Templates/Documents/RFC.md'));
      expect(afterRename.keys, isNot(contains(tpl)));
      final deleted = (plan(ws, const DeleteTemplate(tpl), const Human('Tyler'), clock) as Planned).plan;
      final afterDelete = applyInMemory(current, deleted.changes);
      expect(afterDelete.keys, isNot(contains(tpl)));
      expect(applyInMemory(afterDelete, deleted.inverse.changes), current);
    });
  });

  group('project statuses and labels', () {
    Map<String, String> apply(Map<String, String> files, Edit e) {
      final r = plan(buildWorkspace(files), e, const Human('Tyler'), clock);
      expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
      return applyInMemory(files, (r as Planned).plan.changes);
    }

    test('a team without project_statuses has the default list; a new team writes it, with project_labels', () {
      expect(buildWorkspace(files).teams['ORB']!.projectStatuses, defaultProjectStatuses);
      expect(defaultProjectStatuses, ['Backlog', 'Scoping', 'In Progress', 'Completed', 'Live', 'Canceled']);
      final after = apply(files, const CreateTeam('NEB', 'Nebula'));
      expect(after['Nebula/README.md'], contains('project_statuses:\n  - Backlog\n  - Scoping\n'));
      expect(after['Nebula/README.md'], contains('project_labels: []'));
    });

    test('a new project starts in the team\'s first project status; a status must be one of the team\'s', () {
      final after = apply(files, const CreateProject('ORB', 'Telemetry'));
      expect(buildWorkspace(after).projects['P-ORB-003']!.status, 'Backlog');
      final refused = plan(
        buildWorkspace(files),
        const SetProjectProperty('P-ORB-001', 'status', 'Planning'),
        const Human('Tyler'),
        clock,
      );
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'status-unknown'));
    });

    test('renaming a project status renames it on the team\'s projects; one in use cannot be dropped', () {
      var current = apply(files, const SetProjectProperty('P-ORB-001', 'status', 'In Progress'));
      current = apply(
        current,
        const SetTeamList(
          'ORB',
          'project_statuses',
          ['Backlog', 'Scoping', 'Building', 'Completed', 'Live', 'Canceled'],
          renames: {'In Progress': 'Building'},
        ),
      );
      final ws = buildWorkspace(current);
      expect(ws.projects['P-ORB-001']!.status, 'Building');
      final refused = plan(
        ws,
        const SetTeamList('ORB', 'project_statuses', ['Backlog', 'Scoping', 'Completed', 'Live', 'Canceled']),
        const Human('Tyler'),
        clock,
      );
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'status-in-use'));
    });

    test('project labels are the team\'s project labels, separate from issue labels', () {
      var current = apply(files, const SetTeamList('ORB', 'project_labels', ['platform', 'growth']));
      current = apply(current, const SetProjectProperty('P-ORB-001', 'labels', ['platform']));
      var ws = buildWorkspace(current);
      expect(ws.projects['P-ORB-001']!.labels, ['platform']);
      expect(ws.teams['ORB']!.labels, ['core', 'app', 'docs']); // issue labels untouched
      final refused = plan(ws, const SetProjectProperty('P-ORB-001', 'labels', ['core']), const Human('Tyler'), clock);
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'label-unknown'));
      // Renamed and dropped labels follow onto projects.
      current = apply(current, const SetTeamList('ORB', 'project_labels', ['infra'], renames: {'platform': 'infra'}));
      ws = buildWorkspace(current);
      expect(ws.projects['P-ORB-001']!.labels, ['infra']);
      current = apply(current, const SetTeamList('ORB', 'project_labels', []));
      expect(buildWorkspace(current).projects['P-ORB-001']!.labels, isEmpty);
    });
  });

  group('issue template', () {
    test('a team\'s Templates/Issue.md shapes its Triage issues and seeds each new project\'s template', () {
      var current = applyInMemory(
        files,
        (plan(
          buildWorkspace(files),
          const CreateTemplate('ORB', 'issue'),
          const Human('Tyler'),
          clock,
        ) as Planned).plan.changes,
      );
      const path = 'Orbit/Templates/Issue.md';
      expect(buildWorkspace(current).teams['ORB']!.issueTemplate?.path, path);
      current = {...current, path: current[path]!.replaceFirst('## Why\n', '## Why\n\n## Steps to reproduce\n')};
      final ws = buildWorkspace(current);
      final p = (plan(ws, const CreateIssue('ORB', 'Crash'), const Human('Tyler'), clock) as Planned).plan;
      expect((p.changes.single as Create).text, contains('## Steps to reproduce'));
      final created = applyInMemory(current, p.changes);
      expect(lint(buildWorkspace(created), now: clock.now()).where((x) => x.path == p.changes.single.path), isEmpty);
      final proj = (plan(ws, const CreateProject('ORB', 'Next'), const Human('Tyler'), clock) as Planned).plan;
      final tpl = proj.changes.whereType<Create>().firstWhere((c) => c.path.endsWith('/Templates/Issue.md'));
      expect(tpl.text, contains('## Steps to reproduce'));
    });
  });
}
