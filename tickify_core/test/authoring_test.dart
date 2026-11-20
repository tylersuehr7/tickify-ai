import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Authoring: pods, projects, documents and body edits (TAI app: New pod / New project / Resources / editor).
void main() {
  editGoldens('authoring');

  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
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

  test('a created pod is a pod, lints clean, and can take issues straight away', () {
    final after = run(const CreatePod('NEB', 'Nebula'));
    final ws = buildWorkspace(after);
    expect(ws.pods['NEB']?.name, 'Nebula');
    expect(ws.pods['NEB']?.members, ['Tyler']); // the actor leads a pod that names nobody
    expect(ws.pods['NEB']?.statuses, defaultPodStatuses);
    expect(after.keys, contains('Pods/NEB/README.md')); // the folder is the ID; the name is in the README
    expect(problemsAt(after, 'Pods/NEB'), isEmpty);
    final p = plan(ws, const CreateIssue('NEB', 'First'), const Human('Tyler'), clock);
    expect(p, isA<Planned>());
    expect(((p as Planned).plan.changes.single as Create).path, 'Pods/NEB/Issues/NEB-001.md');
  });

  test('a created project is a folder named by its ID with a README, numbered after the pod\'s last', () {
    final after = run(const CreateProject('ORB', 'Telemetry'));
    final ws = buildWorkspace(after);
    final p = ws.projects['P-ORB-003']!;
    expect((p.title, p.podKey, p.status), ('Telemetry', 'ORB', 'Backlog'));
    expect(p.folder, 'Pods/ORB/Projects/P-ORB-003');
    expect(after.keys.where((k) => k.startsWith('${p.folder}/')), ['${p.folder}/README.md']);
    expect(problemsAt(after, 'Pods/ORB/Projects/P-ORB-003'), isEmpty);
    final issue = plan(ws, const CreateIssue('ORB', 'Wire it up', project: 'P-ORB-003'), const Human('Tyler'), clock);
    expect(issue, isA<Planned>(), reason: issue is Rejected ? '${issue.problem}' : null);
  });

  test('two projects planned in one batch get distinct numbers', () {
    final after = run(const Batch([CreateProject('ORB', 'A'), CreateProject('ORB', 'B')]));
    expect(buildWorkspace(after).projects.keys, containsAll(['P-ORB-003', 'P-ORB-004']));
  });

  test('a created document is indexed, never an issue, and found by its name', () {
    final after = run(const CreateDocument('Pods/ORB/Library', 'Launch notes'));
    final ws = buildWorkspace(after);
    expect(ws.notes['Pods/ORB/Library/Launch notes.md']?.kind, NoteKind.document);
    expect(ws.resolver.resolve('Launch notes'), isA<Resolved>());
  });

  test('WriteBody leaves every byte of the frontmatter alone, and keeps CRLF', () {
    const path = 'Pods/ORB/Library/Crlf.md';
    files = {...files, path: '---\r\ntitle: x\r\n---\r\n\r\n# Old\r\n'};
    final after = run(const WriteBody(path, '\n# New\n\nline\n'));
    expect(after[path], '---\r\ntitle: x\r\n---\r\n\r\n# New\r\n\r\nline\r\n');
  });

  test('WriteBody with the right base hash applies; its inverse restores the file', () {
    const path = 'Pods/ORB/Library/Vision.md';
    final ws = buildWorkspace(files);
    final edit = WriteBody(path, '\n# Vision\n\nEdited.\n', baseHash: ws.notes[path]!.hash);
    final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
    final after = applyInMemory(files, p.changes);
    expect(after[path], endsWith('Edited.\n'));
    expect(applyInMemory(after, p.inverse.changes)[path], files[path]);
  });

  test('a body round-trips: noteBodyText of the written file is what was written', () {
    const path = 'Pods/ORB/Library/Vision.md';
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
    expect(m.title, 'M2 Telemetry');
    expect(m.note.fields.containsKey('status'), isFalse); // never written: it follows from its issues (F-27)
    expect(milestoneStatus(ws, ws.projects['P-ORB-001']!, 'M2'), 'Planned');
    expect(m.note.sections.map((s) => s.name), ['Description', 'Additional notes']);
    expect(m.note.string('target_date'), '2027-02-01');
    expect(problemKeys(after).difference(before), isEmpty);
    // Issues can be put in it straight away.
    final p = plan(ws, const SetProperty('ORB-003', 'milestone', 'M2'), const Human('Tyler'), clock);
    expect(p, isA<Planned>(), reason: p is Rejected ? '${p.problem}' : null);
  });

  test('renaming a milestone retitles it and changes no other file: its path and every link stay', () {
    final before = problemKeys(files);
    final after = run(const RenameMilestone('P-ORB-001', 'M1', 'Serializers'));
    final ws = buildWorkspace(after);
    const folder = 'Pods/ORB/Projects/P-ORB-001/Milestones';
    final m = ws.projects['P-ORB-001']!.milestones['M1']!;
    expect(m.title, 'M1 Serializers');
    expect(m.note.h1, 'M1 Serializers');
    expect(m.note.path, '$folder/P-ORB-001-M1.md');
    expect(m.note.string('title'), 'Serializers');
    expect(
      {
        for (final e in after.entries)
          if (files[e.key] != e.value) e.key,
      },
      {m.note.path},
    );
    expect(problemKeys(after).difference(before), isEmpty, reason: 'no new problems');
    // Issues of M1 still point at it, and their headers still agree with their frontmatter.
    final inM1 = ws.issues.values.where((i) => i.projectId == 'P-ORB-001' && i.milestone == 'M1').toList();
    expect(inM1, isNotEmpty);
    for (final i in inM1) {
      expect(ws.notes[i.path]!.headerLine?.milestone, '[[P-ORB-001-M1|M1]]', reason: i.id);
    }
  });

  test('renaming a project changes its README alone: the title and the heading that carries it; no file moves', () {
    const path = 'Pods/ORB/Projects/P-ORB-001/README.md';
    final after = run(const SetProjectProperty('P-ORB-001', 'title', '  Engine   two '));
    expect(
      {
        for (final e in after.entries)
          if (files[e.key] != e.value) e.key,
      },
      {path},
    );
    expect(after.keys.toSet(), files.keys.toSet());
    final p = buildWorkspace(after).project('P-ORB-001')!;
    expect((p.title, p.readme.h1), ('Engine two', 'P-ORB-001 Engine two'));
    expect(problemsAt(after, 'Pods/ORB/Projects/P-ORB-001'), problemsAt(files, 'Pods/ORB/Projects/P-ORB-001'));
    final empty = plan(
      buildWorkspace(files),
      const SetProjectProperty('P-ORB-001', 'title', '  '),
      const Human('Tyler'),
      clock,
    );
    expect((empty as Rejected).problem.code, 'title-empty');
  });

  test('a project\'s status is edited in its README and nothing else changes', () {
    final path = 'Pods/ORB/Projects/P-ORB-002/README.md';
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
    expect(after['Pods/ORB/Projects/P-ORB-003 Telemetry/README.md'], isNot(contains('lead')));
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
      expect(after['README.md'], startsWith('---\ntype: workspace\ntitle: "Notes"\nformat: 2\n'));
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
        ('---\ntype: pod\nid: AB\n---\n', 'not-convertible'),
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

  group('SetPodList', () {
    test('a custom status can be renamed (its issues follow) and removed once nothing uses it', () {
      var current = run(
        const SetPodList('ORB', 'statuses', [
          'Triage',
          'Backlog',
          'Todo',
          'In Progress',
          'QA',
          'In Review',
          'Done',
          'Canceled',
        ]),
      );
      var ws = buildWorkspace(current);
      // Put an issue in QA, then rename QA → Testing: the issue follows.
      var p = (plan(ws, const SetProperty('ORB-003', 'status', 'QA'), const Human('Tyler'), clock) as Planned).plan;
      current = applyInMemory(current, p.changes);
      ws = buildWorkspace(current);
      p = (plan(
        ws,
        const SetPodList(
          'ORB',
          'statuses',
          ['Triage', 'Backlog', 'Todo', 'In Progress', 'Testing', 'In Review', 'Done', 'Canceled'],
          renames: {'QA': 'Testing'},
        ),
        const Human('Tyler'),
        clock,
      ) as Planned).plan;
      current = applyInMemory(current, p.changes);
      ws = buildWorkspace(current);
      expect(ws.issue('ORB-003')!.status, 'Testing');
      expect(ws.pods['ORB']!.statuses, contains('Testing'));
      // In use: removing it is refused, naming how many issues.
      final refused = plan(ws, const SetPodList('ORB', 'statuses', defaultPodStatuses), const Human('Tyler'), clock);
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'status-in-use'));
      expect((refused as Rejected).problem.message, contains('1 issue'));
    });

    test('renaming a label renames it on every issue that has it; lint stays clean', () {
      final before = problemKeys(files);
      final after = run(const SetPodList('ORB', 'labels', ['core', 'ui', 'docs'], renames: {'app': 'ui'}));
      final ws = buildWorkspace(after);
      expect(ws.issues.values.where((i) => i.labels.contains('app')), isEmpty);
      expect(ws.issues.values.where((i) => i.podKey == 'ORB' && i.labels.contains('ui')), isNotEmpty);
      expect(problemKeys(after).difference(before), isEmpty);
    });
  });

  group('Triage', () {
    Map<String, String> withTriage(Map<String, String> files) => applyInMemory(
      files,
      (plan(
        buildWorkspace(files),
        const SetPodList('ORB', 'statuses', defaultPodStatuses),
        const Human('Tyler'),
        clock,
      ) as Planned).plan.changes,
    );

    test('new pods have a Triage status, first; it is built in', () {
      expect(defaultPodStatuses.first, 'Triage');
      expect(builtinStatuses, contains('Triage'));
      final after = run(const CreatePod('NEB', 'Nebula'));
      expect(buildWorkspace(after).pods['NEB']!.statuses.first, 'Triage');
    });

    test('a Triage issue starts in Triage (when the pod has it) with no priority', () {
      final files2 = withTriage(files);
      final ws = buildWorkspace(files2);
      final p = (plan(ws, const CreateIssue('ORB', 'Crash on save'), const Human('Tyler'), clock) as Planned).plan;
      final n = parseNote(p.changes.single.path, (p.changes.single as Create).text);
      expect((n.string('status'), n.integer('priority')), ('Triage', 0));
      expect(n.headerLine?.raw, contains('**Priority:** None'));
      final after = buildWorkspace(applyInMemory(files2, p.changes));
      expect(lint(after, now: clock.now()).where((x) => x.path == p.changes.single.path), isEmpty);
    });

    test(
      'every pod has Triage, Done and Canceled: a README without one is read as if it had it, and lint fixes it',
      () {
        const readme = 'Pods/ORB/README.md';
        final edited = {
          ...files,
          readme: files[readme]!.replaceFirst('  - Triage\n', '').replaceFirst('  - Canceled\n', ''),
        };
        final ws = buildWorkspace(edited);
        expect(ws.pod('ORB')!.statuses, ['Triage', 'Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled']);
        final p = (plan(ws, const CreateIssue('ORB', 'Idea'), const Human('Tyler'), clock) as Planned).plan;
        final n = parseNote(p.changes.single.path, (p.changes.single as Create).text);
        expect((n.string('status'), n.integer('priority')), ('Triage', 0));
        final missing = lint(ws, now: clock.now()).where((x) => x.code == 'status-required-missing').single;
        expect(missing.message, 'statuses must include Triage, Canceled');
        final fixed = applyInMemory(
          edited,
          (plan(ws, missing.fix!, const Human('Tyler'), clock) as Planned).plan.changes,
        );
        expect(buildWorkspace(fixed).pod('ORB')!.readme.list('statuses'), ws.pod('ORB')!.statuses);
        // They can be reordered, never removed or renamed.
        final removed = plan(
          ws,
          const SetPodList('ORB', 'statuses', ['Triage', 'Backlog', 'Todo', 'In Progress', 'In Review', 'Done']),
          const Human('Tyler'),
          clock,
        );
        expect(removed, isA<Rejected>());
      },
    );

    test('a project issue keeps the template\'s priority', () {
      final p = (plan(
        buildWorkspace(files),
        const CreateIssue('ORB', 'Thing', project: 'P-ORB-001'),
        const Human('Tyler'),
        clock,
      ) as Planned).plan;
      expect(parseNote(p.changes.single.path, (p.changes.single as Create).text).integer('priority'), 3);
    });

    test('moving a Triage issue into a project moves its file and leaves its status: it is still in Triage', () {
      final files2 = withTriage(files);
      var ws = buildWorkspace(files2);
      var p = (plan(ws, const CreateIssue('ORB', 'Crash on save'), const Human('Tyler'), clock) as Planned).plan;
      final files3 = applyInMemory(files2, p.changes);
      ws = buildWorkspace(files3);
      final id = p.changes.single.path.split('/').last.replaceFirst('.md', '');
      p = (plan(ws, MoveIssue(id, toProject: 'P-ORB-001'), const Human('Tyler'), clock) as Planned).plan;
      ws = buildWorkspace(applyInMemory(files3, p.changes));
      expect((ws.issue(id)!.projectId, ws.issue(id)!.status), ('P-ORB-001', 'Triage'));
      expect(ws.issue(id)!.path, 'Pods/ORB/Projects/P-ORB-001/Issues/$id.md');
      expect(ws.issue(id)!.inTriage, isTrue);
    });
  });

  group('document dates', () {
    test('a new document carries created and updated', () {
      final after = run(const CreateDocument('Pods/ORB/Library', 'Launch notes'));
      final n = parseNote('Pods/ORB/Library/Launch notes.md', after['Pods/ORB/Library/Launch notes.md']!);
      expect(
        (n.string('created'), n.string('updated')),
        ('2026-11-12T10:00:00-05:00', '2026-11-12T10:00:00-05:00'),
      ); // date-times (F-19)
      expect(n.h1, 'Launch notes');
      expect(noteBodyText(n), '\n# Launch notes\n');
    });

    test('writing a body stamps updated when the note keeps one, and touches no other frontmatter byte', () {
      const path = 'Pods/ORB/Library/Dated.md';
      files = {...files, path: '---\naliases: [x]\ncreated: 2026-01-01\nupdated: 2026-01-02\n---\n\n# D\n'};
      final after = run(const WriteBody(path, '\n# D\n\nMore.\n'));
      expect(
        after[path],
        '---\naliases: [x]\ncreated: 2026-01-01\nupdated: 2026-11-12T10:00:00-05:00\n---\n\n# D\n\nMore.\n',
      );
    });
  });

  group('templates', () {
    Map<String, String> apply(Map<String, String> files, Edit e) {
      final r = plan(buildWorkspace(files), e, const Human('Tyler'), clock);
      expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
      return applyInMemory(files, (r as Planned).plan.changes);
    }

    const tpl = '.templates/Documents/Design review.md';

    test(
      'a document template lives in the pod\'s Templates/Documents, is a template (not a document), and is listed',
      () {
        final after = apply(files, const CreateTemplate('document', name: 'Design review'));
        final ws = buildWorkspace(after);
        expect(ws.notes[tpl]?.kind, NoteKind.template);
        expect(documentTemplates(ws).map((n) => n.path), [tpl]);
      },
    );

    test('a document made from a template gets its body, with placeholders filled and the title as its heading', () {
      var current = {
        ...files,
        tpl: '---\ntags: [template]\n---\n\n# {{title}}\n\nWritten {{date}} for {{pod}}.\n\n## Decision\n',
      };
      current = apply(current, const CreateDocument('Pods/ORB/Library', 'Cache layer', template: tpl));
      expect(
        current['Pods/ORB/Library/Cache layer.md'],
        '---\nstatus: Draft\nversion: "1.0"\ncreated: 2026-11-12T10:00:00-05:00\nupdated: 2026-11-12T10:00:00-05:00\n---\n\n# Cache layer\n\nWritten 2026-11-12 for '
        'Orbit.\n\n## Decision\n',
      );
    });

    test('a template without a heading gets the title on top', () {
      final current = apply({
        ...files,
        tpl: 'Just notes.\n',
      }, const CreateDocument('Pods/ORB/Library', 'Raw', template: tpl));
      expect(current['Pods/ORB/Library/Raw.md'], endsWith('---\n\n# Raw\n\nJust notes.\n'));
    });

    test('a template that is not a template of the folder\'s pod is refused', () {
      final r = plan(
        buildWorkspace(files),
        const CreateDocument('Pods/ORB/Library', 'X', template: 'Pods/ORB/Library/Vision.md'),
        const Human('Tyler'),
        clock,
      );
      expect(r, isA<Rejected>().having((r) => r.problem.code, 'code', 'not-template'));
    });

    test('the project template shapes each new project\'s README; without one the built-in is used', () {
      final builtIn = apply(files, const CreateProject('ORB', 'Plain'));
      final plain = builtIn['Pods/ORB/Projects/P-ORB-003/README.md']!;
      // Its title stays the first heading; the brief's sections follow it.
      expect(plain, contains('# P-ORB-003 Plain\n\n# 👀 Background\n\n[Explain the purpose'));
      expect(plain, contains('# 📊 Success Metrics'));
      expect(plain, endsWith('# ⚖️ Open Decisions\n\n[Checklist of any open questions / decisions made.]\n'));
      var current = apply(files, const CreateTemplate('project'));
      expect(current['.templates/Project.md'], contains('# 📊 Success Metrics')); // starts as the built-in
      current = {...current, '.templates/Project.md': '# {{id}} {{title}}\n\n## Bet\n\n## Appetite\n'};
      current = apply(current, const CreateProject('ORB', 'Search'));
      final readme = current['Pods/ORB/Projects/P-ORB-003/README.md']!;
      expect(readme, endsWith('---\n\n# P-ORB-003 Search\n\n## Bet\n\n## Appetite\n'));
      expect(readme, isNot(contains('Success metrics')));
      expect(problemKeys(current).where((p) => p.contains('P-ORB-003')), isEmpty);
    });

    test('a template can be edited (WriteBody), renamed and deleted; each undoes exactly', () {
      var current = apply(files, const CreateTemplate('document', name: 'Design review'));
      current = apply(current, const WriteBody(tpl, '\n# {{title}}\n\n## Options\n'));
      expect(current[tpl], endsWith('## Options\n'));
      final ws = buildWorkspace(current);
      final renamed = (plan(ws, const RenameTemplate(tpl, 'RFC'), const Human('Tyler'), clock) as Planned).plan;
      final afterRename = applyInMemory(current, renamed.changes);
      expect(afterRename.keys, contains('.templates/Documents/RFC.md'));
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

    test('a pod without project_statuses has the default list; a new pod writes it, with project_labels', () {
      expect(buildWorkspace(files).pods['ORB']!.projectStatuses, defaultProjectStatuses);
      expect(defaultProjectStatuses, ['Backlog', 'Scoping', 'In Progress', 'Completed', 'Live', 'Canceled']);
      final after = apply(files, const CreatePod('NEB', 'Nebula'));
      expect(after['Pods/NEB/README.md'], contains('project_statuses:\n  - Backlog\n  - Scoping\n'));
      expect(after['Pods/NEB/README.md'], contains('project_labels: []'));
    });

    test('a new project starts in the pod\'s first project status; a status must be one of the pod\'s', () {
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

    test('renaming a project status renames it on the pod\'s projects; one in use cannot be dropped', () {
      var current = apply(files, const SetProjectProperty('P-ORB-001', 'status', 'In Progress'));
      current = apply(
        current,
        const SetPodList(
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
        const SetPodList('ORB', 'project_statuses', ['Backlog', 'Scoping', 'Completed', 'Live', 'Canceled']),
        const Human('Tyler'),
        clock,
      );
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'status-in-use'));
    });

    test('project labels are the pod\'s project labels, separate from issue labels', () {
      var current = apply(files, const SetPodList('ORB', 'project_labels', ['platform', 'growth']));
      current = apply(current, const SetProjectProperty('P-ORB-001', 'labels', ['platform']));
      var ws = buildWorkspace(current);
      expect(ws.projects['P-ORB-001']!.labels, ['platform']);
      expect(ws.pods['ORB']!.labels, ['core', 'app', 'docs']); // issue labels untouched
      final refused = plan(ws, const SetProjectProperty('P-ORB-001', 'labels', ['core']), const Human('Tyler'), clock);
      expect(refused, isA<Rejected>().having((r) => r.problem.code, 'code', 'label-unknown'));
      // Renamed and dropped labels follow onto projects.
      current = apply(current, const SetPodList('ORB', 'project_labels', ['infra'], renames: {'platform': 'infra'}));
      ws = buildWorkspace(current);
      expect(ws.projects['P-ORB-001']!.labels, ['infra']);
      current = apply(current, const SetPodList('ORB', 'project_labels', []));
      expect(buildWorkspace(current).projects['P-ORB-001']!.labels, isEmpty);
    });
  });

  group('issue template', () {
    test(
      'the workspace\'s .templates/Issue.md shapes every new issue, in a project or not; without it, the built-in',
      () {
        const path = '.templates/Issue.md';
        final none = {...files}..remove(path);
        expect(buildWorkspace(none).issueTemplate, isNull);
        var current = applyInMemory(
          none,
          (plan(
            buildWorkspace(none),
            const CreateTemplate('issue'),
            const Human('Tyler'),
            clock,
          ) as Planned).plan.changes,
        );
        expect(buildWorkspace(current).issueTemplate?.path, path);
        expect(
          plan(buildWorkspace(current), const CreateTemplate('issue'), const Human('Tyler'), clock),
          isA<Rejected>(),
        );
        current = {
          ...current,
          path: current[path]!.replaceFirst('## Description\n', '## Description\n\n## Steps to reproduce\n'),
        };
        final ws = buildWorkspace(current);
        for (final edit in [
          const CreateIssue('ORB', 'Crash'),
          const CreateIssue('HAR', 'Crash', project: 'P-HAR-001'),
        ]) {
          final p = (plan(ws, edit, const Human('Tyler'), clock) as Planned).plan;
          expect((p.changes.single as Create).text, contains('## Steps to reproduce'));
          final created = applyInMemory(current, p.changes);
          expect(
            lint(buildWorkspace(created), now: clock.now()).where((x) => x.path == p.changes.single.path),
            isEmpty,
          );
        }
      },
    );
  });
}
