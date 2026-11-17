import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

/// A canonical description of everything the model derives, for comparing two workspaces.
String summary(Workspace ws) {
  final b = StringBuffer()..writeln('info ${ws.info.format} ${ws.info.writable} ${ws.info.notWritableReason}');
  for (final t in ws.teams.values.toList()..sort((a, b) => a.key.compareTo(b.key))) {
    b.writeln(
      'team ${t.key} ${t.folder} ${t.statuses} ${t.resolvesBlockers} ${t.agentForbiddenStatuses} '
      '${t.claimTtlHours} ${t.members} ${t.agents}',
    );
  }
  for (final p in ws.projects.values.toList()..sort((a, b) => a.id.compareTo(b.id))) {
    b.writeln(
      'project ${p.id} ${p.folder} ${p.status} ${p.milestones.keys} ${p.boardPath} '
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
  for (final e in ws.boards.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
    b.writeln('board ${e.key} ${hashText(e.value)}');
  }
  for (final p in ws.problems.map((p) => '$p').toList()..sort()) {
    b.writeln('problem $p');
  }
  return b.toString();
}

void main() {
  final root = '${Directory.current.path}/../fixtures/vault-v1';
  late Map<String, String> files;
  late Workspace ws;
  setUpAll(() async {
    final fs = LocalFs(root);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    ws = await loadWorkspace(fs);
  });

  group('vault-v1 matches EXPECTED-vault-v1.md', () {
    test('counts', () {
      expect(ws.info.writable, isTrue);
      expect(ws.teams.keys.toSet(), {'ORB', 'HAR'});
      expect(ws.projects.keys.toSet(), {'P-ORB-001', 'P-ORB-002', 'P-HAR-001'});
      expect(ws.issues.length, 29);
      expect(ws.issuesWhere(project: 'P-ORB-001').length, 13);
      expect(ws.issuesWhere(project: 'P-ORB-002').length, 4);
      expect(ws.issuesWhere(project: 'P-HAR-001').length, 10);
      expect(ws.issues.values.where((i) => i.inTriage).map((i) => i.id), ['ORB-018', 'ORB-019']);
      expect(ws.issues.values.where((i) => i.type == IssueType.epic).map((i) => i.id).toSet(), {
        'ORB-001',
        'ORB-010',
        'ORB-014',
        'HAR-001',
        'HAR-006',
      });
      expect(ws.projects.values.fold<int>(0, (a, p) => a + p.milestones.length), 5);
      expect(ws.notes.values.where((n) => n.kind == NoteKind.document).length, 2);
      expect(ws.notes.values.where((n) => n.kind == NoteKind.template).length, 3);
      expect(ws.otherPaths.where((p) => p.endsWith('Board.base')).length, 3);
      expect(ws.otherPaths.where((p) => !p.endsWith('Board.base')), ['notes.txt']);
      // Boards' texts are kept (F-32: TickifyAI adds a milestone's view), attachments' aren't.
      expect(ws.boards.keys, hasLength(3));
      expect(ws.boards['Orbit/Projects/P-ORB-001 Engine/Board.base'], contains('name: M1'));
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
    test('teams, templates, claims, aliases', () {
      final har = ws.team('HAR')!;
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
    test('format 2', () {
      final w = buildWorkspace({...files, 'README.md': files['README.md']!.replaceFirst('format: 1', 'format: 2')});
      expect(w.info.writable, isFalse);
      expect(w.info.notWritableReason, 'format 2 is newer than this TickifyAI supports (1): update TickifyAI');
      expect(w.problems.map((p) => p.code).toSet(), {'team-format-mismatch'});
    });
  });
}
