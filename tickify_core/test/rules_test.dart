import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final now = DateTime.parse('2026-11-10T12:00:00-05:00'); // EXPECTED-vault-v2.md's NOW

void main() {
  late Map<String, String> files;
  late Workspace ws;
  setUpAll(() async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    ws = buildWorkspace(files);
  });

  test('ready at NOW (EXPECTED)', () {
    expect(ws.issues.values.where((i) => isReady(ws, i, now)).map((i) => i.id).toSet(), {
      'ORB-007',
      'ORB-011',
      'ORB-013',
      'ORB-019',
      'HAR-004',
      'HAR-007',
      'HAR-008',
    });
  });

  test('claim liveness at NOW (EXPECTED)', () {
    expect(
      {
        for (final id in ['ORB-004', 'ORB-015', 'ORB-011', 'HAR-004']) id: isClaimLive(ws, ws.issue(id)!, now),
      },
      {'ORB-004': true, 'ORB-015': true, 'ORB-011': false, 'HAR-004': false},
    );
  });

  group('next at NOW (EXPECTED)', () {
    const cases = {
      ('P-ORB-001', 'M0'): 'ORB-007',
      ('P-ORB-001', 'M1'): 'ORB-011',
      ('P-ORB-001', null): 'ORB-007',
      ('P-ORB-002', 'M1'): null,
      ('P-ORB-002', null): null,
      ('P-HAR-001', 'M1'): 'HAR-004',
      ('P-HAR-001', 'M2'): 'HAR-007',
      ('P-HAR-001', null): 'HAR-004',
    };
    cases.forEach((key, expected) {
      test('${key.$1} ${key.$2 ?? '(project)'} → $expected', () {
        expect(nextIssue(ws, ws.project(key.$1)!, milestone: key.$2, now: now)?.id, expected);
      });
    });
  });

  group('claim expiry boundary (F-18)', () {
    Workspace withClaim(String at, {String ttl = '8'}) {
      const path = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md';
      final text = files[path]!.replaceFirst(
        'waiting_on: []\n',
        'waiting_on: []\nclaimed_by: claude/x\nclaimed_at: $at\n',
      );
      final pod = files['Pods/ORB/README.md']!.replaceFirst('claim_ttl_hours: 8', 'claim_ttl_hours: $ttl');
      return buildWorkspace({...files, path: text, 'Pods/ORB/README.md': pod});
    }

    test('exactly the TTL old: expired', () {
      final w = withClaim('2026-11-10T04:00:00-05:00');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isFalse);
      expect(nextIssue(w, w.project('P-ORB-001')!, milestone: 'M0', now: now)?.id, 'ORB-007');
    });
    test('one minute younger: live, and next moves on', () {
      final w = withClaim('2026-11-10T04:01:00-05:00');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
      expect(nextIssue(w, w.project('P-ORB-001')!, milestone: 'M0', now: now)?.id, isNull);
    });
    test('fractional TTL and offsets', () {
      final w = withClaim('2026-11-10T16:31:00Z', ttl: '0.5'); // 29 min old at NOW (17:00Z)
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
      expect(isClaimLive(w, w.issue('ORB-007')!, now.add(const Duration(minutes: 1))), isFalse);
    });
    test('an unreadable claimed_at counts as live', () {
      final w = withClaim('yesterday-ish');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
    });
  });

  group('checkStatusChange (AG-4)', () {
    const agent = Agent('claude', 'tai-m1-1');
    const lead = Human('Tyler');
    String result(RuleResult r) => r is Refused ? r.problem.code : 'allowed';

    test('agents may not set Done; the lead may', () {
      final i = ws.issue('ORB-003')!; // In Review, every criterion checked
      expect(result(checkStatusChange(ws, i, 'Done', agent)), 'rule-forbidden-status');
      expect(result(checkStatusChange(ws, i, 'Done', lead)), 'allowed');
    });
    test('In Review needs every criterion checked for agents; the lead may anyway', () {
      final open = ws.issue('ORB-007')!; // one open criterion
      expect(result(checkStatusChange(ws, open, 'In Review', agent)), 'rule-criteria-open');
      expect(result(checkStatusChange(ws, open, 'In Review', lead)), 'allowed');
      expect(result(checkStatusChange(ws, ws.issue('HAR-003')!, 'In Review', agent)), 'allowed'); // all checked
    });
    test('unknown statuses are refused for everyone; ordinary moves are allowed', () {
      expect(result(checkStatusChange(ws, ws.issue('ORB-007')!, 'Doing', lead)), 'rule-status-unknown');
      expect(result(checkStatusChange(ws, ws.issue('ORB-007')!, 'In Progress', agent)), 'allowed');
    });
    test('Harbor uses the F-5 default forbidden statuses', () {
      expect(result(checkStatusChange(ws, ws.issue('HAR-003')!, 'Done', agent)), 'rule-forbidden-status');
    });
  });

  group('projects and milestones', () {
    Project withStatus(String? s) {
      final p = ws.project('P-ORB-001')!;
      return Project(
        id: p.id,
        title: p.title,
        folder: p.folder,
        podKey: p.podKey,
        status: s,
        targetDate: null,
        repos: const [],
        readme: p.readme,
        template: p.template,
        milestones: const {},
      );
    }

    test('a project with no status is in Backlog', () {
      expect(projectStatus(withStatus(null)), 'Backlog');
      expect(projectStatus(withStatus('Live')), 'Live');
    });

    test('underway and finished', () {
      expect(isUnderway(withStatus('In Progress')), isTrue);
      expect(isUnderway(withStatus('Active')), isTrue);
      expect(isUnderway(withStatus('Backlog')), isFalse);
      expect(isUnderway(withStatus(null)), isFalse);
      expect(isFinished(withStatus('Live')), isTrue);
      expect(isFinished(withStatus('Canceled')), isTrue);
      expect(isFinished(withStatus('In Progress')), isFalse);
    });

    test('project progress: done issues out of those not canceled', () {
      final p = ws.project('P-ORB-001')!;
      final issues = ws.issues.values.where((i) => i.projectId == p.id).toList();
      final (:done, :total) = projectProgress(ws, p);
      expect(total, issues.where((i) => i.status != 'Canceled').length);
      expect(done, issues.where((i) => i.status == 'Done').length);
      expect(done, lessThanOrEqualTo(total));
    });

    test('milestone progress: Done and In Review against the issues not canceled; canceled ones are counted apart', () {
      final p = ws.project('P-ORB-001')!;
      final issues = ws.index.workOrder(p, milestone: 'M0');
      final r = milestoneProgress(ws, p, 'M0');
      expect(r.total + r.left, issues.length);
      expect(r.left, issues.where((i) => i.status == 'Canceled').length);
      expect(r.done, issues.where((i) => i.status == 'Done').length);
      expect(r.inReview, issues.where((i) => i.status == 'In Review').length);
    });
  });

  group('workflow lists', () {
    test('a new status goes before the closing ones', () {
      expect(insertStatusAt(['Backlog', 'Todo', 'Done', 'Canceled']), 2);
      expect(insertStatusAt(['Backlog', 'Completed', 'Live']), 1);
      expect(insertStatusAt(['A', 'B']), 2);
    });

    test('a milestone\'s status follows from its issues: canceled ones left out (F-27)', () {
      const pod =
          '---\ntype: pod\nid: ORB\nname: Orbit\nformat: 2\nstatuses: [Triage, Backlog, Todo, In Progress, In Review, Done, Canceled]\nmembers: [Tyler]\n---\n';
      const p = 'Pods/ORB/Projects/P-ORB-001';
      String status(List<String> statuses) {
        final w = buildWorkspace({
          'README.md': '---\ntype: workspace\nformat: 2\n---\n',
          'Pods/ORB/README.md': pod,
          '$p/README.md': '---\ntype: project\nid: P-ORB-001\ntitle: Engine\npod: ORB\n---\n',
          '$p/Milestones/P-ORB-001-M1.md': '---\nid: M1\nproject: P-ORB-001\ntitle: One\n---\n',
          for (final (k, s) in statuses.indexed)
            '$p/Issues/ORB-00${k + 1}.md':
                '---\nid: ORB-00${k + 1}\ntitle: T\ntype: issue\nstatus: $s\nmilestone: M1\n---\n',
        });
        return milestoneStatus(w, w.project('P-ORB-001')!, 'M1');
      }

      expect(status([]), 'Planned'); // nothing in it yet
      expect(status(['Triage', 'Backlog', 'Todo']), 'Planned'); // nothing started
      expect(status(['Todo', 'In Progress']), 'In Progress');
      expect(status(['Todo', 'In Review']), 'In Progress');
      expect(status(['Backlog', 'Done']), 'In Progress');
      expect(status(['Done', 'Done']), 'Done');
      expect(status(['Done', 'Canceled']), 'Done'); // canceled issues don't count
      expect(status(['Todo', 'Canceled']), 'Planned');
      expect(status(['Canceled', 'Canceled']), 'Canceled'); // it has issues, and none is left
      expect(milestoneStatuses, ['Planned', 'In Progress', 'Done', 'Canceled']);
    });

    test('each kind reads its own list and counts its own uses', () {
      final pod = ws.pod('ORB')!;
      expect(statusesOf(pod, StatusKind.issue), pod.statuses);
      expect(statusesOf(pod, StatusKind.project), pod.projectStatuses);
      final issues = statusUseCounts(ws, pod, StatusKind.issue);
      expect(issues['Todo'], ws.issues.values.where((i) => i.podKey == 'ORB' && i.status == 'Todo').length);
      expect(issues.values.fold(0, (a, b) => a + b), ws.issues.values.where((i) => i.podKey == 'ORB').length);
      expect(labelUseCount(ws, pod, 'core', forProjects: false), greaterThan(0));
      expect(labelUseCount(ws, pod, 'core', forProjects: true), 0);
    });

    test('a pod key from its name: initials of several words, else three letters, made unique', () {
      expect(suggestPodKey('Payment Gateway', {}), 'PG');
      expect(suggestPodKey('Nebula', {}), 'NEB');
      expect(suggestPodKey('Nebula', {'NEB'}), 'NEBA');
      expect(suggestPodKey('X', {}), '');
      expect(suggestPodKey('42', {}), '');
    });
  });

  group('bulk edits', () {
    test('set only where the value differs; toggle removes from all or adds to those without', () {
      final a = ws.issue('ORB-007')!, b = ws.issue('ORB-003')!;
      final set = setOnEach([a, b], 'status', a.status, (i) => i.status);
      expect(set.map((e) => (e as SetProperty).issue), [if (b.status != a.status) b.id]);
      expect(
        toggleOnEach([a, b], 'labels', 'core', (i) => i.labels.contains('core')).length,
        a.labels.contains('core') && b.labels.contains('core')
            ? 2
            : [a, b].where((i) => !i.labels.contains('core')).length,
      );
    });

    test('as one edit: none, the one, or a Batch', () {
      expect(asOneEdit([]), isNull);
      expect(asOneEdit([const SetProperty('ORB-007', 'status', 'Todo')]), isA<SetProperty>());
      expect(
        asOneEdit([const SetProperty('ORB-007', 'status', 'Todo'), const SetProperty('ORB-003', 'status', 'Todo')]),
        isA<Batch>(),
      );
    });
  });

  group('backlinks', () {
    test('every note linking to a note, by any form of link (heading, alias), once per line', () {
      final vision = backlinksTo(ws, 'Pods/ORB/Library/Vision.md');
      expect(vision.map((b) => (b.path, b.line)), [
        ('Pods/ORB/Projects/P-ORB-001/Library/Design.md', 5), // [[Vision#Goals]]
        ('Pods/ORB/Projects/P-ORB-001/Library/Design.md', 6), // [[North Star]] (its alias)
      ]);
      expect(vision.first.text, '- Heading: [[Vision#Goals]]');
    });

    test('an issue is linked from a document and from its epic\'s list; not from frontmatter or header lines', () {
      final from = backlinksTo(ws, ws.issue('ORB-003')!.path).map((b) => b.path).toSet();
      expect(from, {
        'Pods/ORB/Projects/P-ORB-001/Library/Design.md',
        ws.issue('ORB-001')!.path, // the epic's ## Issues list
      });
      // ORB-006 names ORB-004 in blocked_by (frontmatter): a relation, not a mention.
      expect(backlinksTo(ws, ws.issue('ORB-004')!.path).map((b) => b.path), isNot(contains(ws.issue('ORB-006')!.path)));
      // Every issue's header line links its milestone: structure, not a mention.
      final m0 = ws.project('P-ORB-001')!.milestones['M0']!.note.path;
      expect(backlinksTo(ws, m0).where((b) => ws.notes[b.path]?.kind == NoteKind.issue), isEmpty);
    });

    test('templates are not linkers, and a note does not link to itself', () {
      for (final n in ws.notes.values) {
        for (final b in backlinksTo(ws, n.path)) {
          expect(b.path, isNot(n.path));
          expect(ws.notes[b.path]!.kind, isNot(NoteKind.template));
        }
      }
    });
  });
}
