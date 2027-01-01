import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

/// A canonical description of everything the model derives, for comparing two workspaces.
String summary(Workspace ws) {
  final b = StringBuffer()..writeln('info ${ws.info.format} ${ws.info.writable} ${ws.info.notWritableReason}');
  for (final t in ws.pods.values.toList()..sort((a, b) => a.key.compareTo(b.key))) {
    b.writeln(
      'pod ${t.key} ${t.folder} ${t.statuses} ${t.resolvesBlockers} ${t.agentForbiddenStatuses} '
      '${t.claimTtlHours} ${t.members} ${t.agents}',
    );
  }
  for (final p in ws.projects.values.toList()..sort((a, b) => a.id.compareTo(b.id))) {
    b.writeln(
      'project ${p.id} ${p.folder} ${p.status} ${p.milestones.keys} '
      '${p.template?.properties.map((s) => '${s.key}:${s.type.name}')}',
    );
  }
  for (final i in ws.issues.values.toList()..sort((a, b) => a.id.compareTo(b.id))) {
    b.writeln(
      'issue ${i.id} ${i.projectId} ${i.type.name} ${i.status} ${i.milestone} ${i.priority} ${i.labels} '
      '${i.blockedBy} ${i.parent} ${i.waitingOn} ${i.claim?.by} ${i.claim?.at} ${i.note.hash} '
      'blocks=${ws.index.blocks(i.id)} children=${ws.index.children(i.id)}',
    );
  }
  for (final p in ws.problems.map((p) => '$p').toList()..sort()) {
    b.writeln('problem $p');
  }
  return b.toString();
}

void main() {
  final root = '${Directory.current.path}/../fixtures/vault-v2';
  late Map<String, String> files;
  late Workspace ws;
  setUpAll(() async {
    final fs = LocalFs(root);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    ws = await loadWorkspace(fs);
  });

  group('vault-v2 matches EXPECTED-vault-v2.md', () {
    test('counts', () {
      expect(ws.info.writable, isTrue);
      expect(ws.pods.keys.toSet(), {'ORB', 'HAR'});
      expect(ws.projects.keys.toSet(), {'P-ORB-001', 'P-ORB-002', 'P-HAR-001'});
      expect(ws.issues.length, 29);
      expect(ws.issuesWhere(project: 'P-ORB-001').length, 13);
      expect(ws.issuesWhere(project: 'P-ORB-002').length, 4);
      expect(ws.issuesWhere(project: 'P-HAR-001').length, 10);
      expect(ws.issues.values.where((i) => i.projectId == null).map((i) => i.id), ['ORB-018', 'ORB-019']);
      expect(ws.issues.values.where((i) => i.inTriage).map((i) => i.id), ['ORB-018']); // Triage is a status (F-10)
      expect(ws.issues.values.where((i) => i.type == IssueType.epic).map((i) => i.id).toSet(), {
        'ORB-001',
        'ORB-010',
        'ORB-014',
        'HAR-001',
        'HAR-006',
      });
      expect(ws.projects.values.fold<int>(0, (a, p) => a + p.milestones.length), 5);
      expect(ws.notes.values.where((n) => n.kind == NoteKind.document).length, 2);
      expect(ws.notes.values.where((n) => n.kind == NoteKind.template).length, 1);
      expect(ws.issueTemplate?.properties.map((s) => s.key), containsAll(['risk', 'reviewers', 'tdp_ids']));
      expect(ws.otherPaths, ['notes.txt']);
      expect(ws.problems, isEmpty);
    });
    test('blocks', () {
      const expected = {
        'ORB-001': ['ORB-010'],
        'ORB-002': ['ORB-003', 'ORB-007', 'ORB-013'],
        'ORB-003': ['ORB-004', 'ORB-007', 'ORB-016'],
        'ORB-004': ['ORB-006'],
        'ORB-011': ['ORB-012'],
        'ORB-015': ['ORB-016'],
        'HAR-001': ['HAR-006'],
        'HAR-002': ['HAR-003'],
        'HAR-003': ['HAR-004'],
        'HAR-004': ['HAR-005'],
      };
      for (final id in ws.issues.keys) {
        expect(ws.index.blocks(id), expected[id] ?? const <String>[], reason: id);
      }
    });
    test('children', () {
      expect(ws.index.children('ORB-001'), [for (var n = 2; n <= 9; n++) 'ORB-00$n']);
      expect(ws.index.children('ORB-010'), ['ORB-011', 'ORB-012', 'ORB-013']);
      expect(ws.index.children('ORB-014'), ['ORB-015', 'ORB-016', 'ORB-017']);
      expect(ws.index.children('HAR-001'), ['HAR-002', 'HAR-003', 'HAR-004', 'HAR-005']);
      expect(ws.index.children('HAR-006'), ['HAR-007', 'HAR-008', 'HAR-010']);
      expect(ws.issue('HAR-009')!.parent, isNull);
    });
    test('pods, templates, claims, aliases', () {
      final har = ws.pod('HAR')!;
      expect(
        '${(har.resolvesBlockers, har.agentForbiddenStatuses, har.claimTtlHours, har.lead)}',
        '([In Review, Done, Canceled], [Done], 4, Tyler)',
      );
      final t = ws.project('P-HAR-001')!.template!;
      expect(
        (t['risk']!.type, t['reviewers']!.type, t['estimate']!.type, t['schema']),
        (PropertyType.text, PropertyType.list, PropertyType.number, null),
      );
      expect(ws.project('P-ORB-001')!.template!['tdp_ids']!.type, PropertyType.list);
      expect(ws.issue('ORB-004')!.claim!.at, DateTime.parse('2026-11-10T09:00:00-05:00'));
      expect(ws.issue('HAR-010')!.type, IssueType.issue); // type: ticket (F-36)
      expect(ws.issue('HAR-009')!.aliases, ['ORB-020']);
      expect(ws.index.workOrder(ws.project('P-ORB-001')!).map((i) => i.id).take(3), ['ORB-001', 'ORB-002', 'ORB-003']);
      expect(ws.index.workOrder(ws.project('P-HAR-001')!, milestone: 'M2').map((i) => i.id), [
        'HAR-006',
        'HAR-007',
        'HAR-008',
        'HAR-009',
        'HAR-010',
      ]);
    });
  });

  test('withText equals a full reload for every file, edited and removed', () {
    final base = buildWorkspace(files);
    expect(summary(base), summary(ws));
    for (final path in files.keys) {
      final text = files[path]!;
      final edited = text.contains('status: Todo')
          ? text.replaceFirst('status: Todo', 'status: Done')
          : '$text\nedited\n';
      expect(
        summary(base.withText(path, edited)),
        summary(buildWorkspace({...files, path: edited})),
        reason: 'edit $path',
      );
      expect(summary(base.withText(path, null)), summary(buildWorkspace({...files}..remove(path))), reason: 'rm $path');
    }
  });

  group('read-only workspaces (F-2, WS-6, WS-7)', () {
    test('no workspace README', () {
      final w = buildWorkspace({...files}..remove('README.md'));
      expect(w.info.writable, isFalse);
      expect(w.info.notWritableReason, 'not a TickifyAI workspace: no README.md with type: workspace');
    });
    test('a README without type: workspace', () {
      final w = buildWorkspace({...files, 'README.md': '# My notes\n'});
      expect(
        (w.info.writable, w.info.notWritableReason),
        (false, 'not a TickifyAI workspace: no README.md with type: workspace'),
      );
    });
    test('an older format is read-only and says to convert it', () {
      final w = buildWorkspace({...files, 'README.md': files['README.md']!.replaceFirst('format: 2', 'format: 1')});
      expect((w.info.writable, w.info.canConvert), (false, true));
      expect(w.info.notWritableReason, 'this workspace is format 1: convert it to format 2 (tickify migrate)');
    });
    test('a newer format', () {
      final w = buildWorkspace({...files, 'README.md': files['README.md']!.replaceFirst('format: 2', 'format: 3')});
      expect(w.info.writable, isFalse);
      expect(w.info.notWritableReason, 'format 3 is newer than this TickifyAI supports (2): update TickifyAI');
      expect(w.problems.map((p) => p.code).toSet(), {'pod-format-mismatch'});
    });
  });

  group('a scoped load and old IDs (F-12 keeps them in aliases)', () {
    final fixture = '${Directory.current.path}/../fixtures/vault-v2';
    const blocked = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md'; // blocked_by: []
    const child = 'Pods/HAR/Projects/P-HAR-001/Issues/HAR-002.md';
    const epic = 'Pods/HAR/Projects/P-HAR-001/Issues/HAR-006.md';
    late Map<String, String> files;
    setUpAll(() async {
      final fs = LocalFs(fixture);
      files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    });

    test('an old ID asked for by name loads the issue that had it, body and all', () async {
      final ws = await loadScoped(MemoryFs(files), issues: {'ORB-020'});
      final i = ws.index.resolveIssue('ORB-020');
      expect(i?.id, 'HAR-009');
      expect(i!.note.text, files[i.path]);
      expect(
        i.note.sections.map((s) => s.name),
        buildWorkspace(files).issue('HAR-009')!.note.sections.map((s) => s.name),
      );
      expect(i.note.sections, isNotEmpty);
      // Its project came with it, as for an issue named by its own ID.
      expect(ws.project('P-HAR-001')?.milestones.keys, buildWorkspace(files).project('P-HAR-001')!.milestones.keys);
      // Beside another name too.
      final both = await loadScoped(MemoryFs(files), issues: {'ORB-008', 'ORB-020'});
      expect(both.index.resolveIssue('ORB-020')?.id, 'HAR-009');
      expect(both.issue('ORB-008'), isNotNull);
    });

    test('a hand-written blocked_by with an old ID resolves as in a full load', () async {
      final own = {...files, blocked: files[blocked]!.replaceFirst('blocked_by: []', 'blocked_by:\n  - "[[ORB-020]]"')};
      final full = buildWorkspace(own);
      expect(full.index.blockers(full.issue('ORB-008')!).map((b) => b.id), ['HAR-009']);
      for (final ws in [
        await loadScoped(MemoryFs(own), issues: {'ORB-008'}),
        await loadScoped(MemoryFs(own), projects: {'P-ORB-001'}, bodies: false),
        await loadScoped(MemoryFs(own), pods: {'ORB'}, bodies: false),
      ]) {
        final i = ws.issue('ORB-008')!;
        expect(ws.index.blockers(i).map((b) => b.id), ['HAR-009']);
        expect(isReady(ws, i, DateTime.parse('2026-11-12T10:00:00-05:00')), isFalse);
        expect(ws.index.blocks('HAR-009'), full.index.blocks('HAR-009'));
      }
    });

    test('a hand-written parent with an old ID resolves as in a full load', () async {
      final own = {
        ...files,
        epic: files[epic]!.replaceFirst('\nestimate:', '\naliases:\n  - ORB-099\nestimate:'),
        child: files[child]!.replaceFirst('parent: "[[HAR-001]]"', 'parent: "[[ORB-099]]"'),
      };
      expect(own[epic], isNot(files[epic]));
      expect(own[child], isNot(files[child]));
      final full = buildWorkspace(own);
      final ws = await loadScoped(MemoryFs(own), issues: {'HAR-002'});
      expect(ws.index.resolveIssue(ws.issue('HAR-002')!.parent!)?.id, 'HAR-006');
      expect(ws.index.children('HAR-006'), full.index.children('HAR-006'));
    });

    test('with nothing unresolved, only what was asked for is read', () async {
      final ws = await loadScoped(MemoryFs(files), issues: {'ORB-008'});
      expect(ws.issues.keys, containsAll(['ORB-008', 'ORB-001']));
      expect(ws.issues.values.where((i) => i.podKey != 'ORB'), isEmpty);
      expect(ws.unparsed, contains('Pods/HAR/Projects/P-HAR-001/Issues/HAR-009.md'));
      final linked = await loadScoped(MemoryFs(files), issues: {'[[ORB-008]]'});
      expect(linked.issue('ORB-008'), isNotNull);
      expect(linked.unparsed, contains('Pods/HAR/Projects/P-HAR-001/Issues/HAR-009.md'));
      // A name nothing has reads every issue's frontmatter once, and still finds nothing.
      final none = await loadScoped(MemoryFs(files), issues: {'ZZZ-404'});
      expect(none.index.resolveIssue('ZZZ-404'), isNull);
    });
  });
}
