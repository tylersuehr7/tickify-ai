import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Lists over the workspace: what they hold, the Triage filter, grouping by pod and project, folding, the board.
void main() {
  late Workspace ws;
  final now = DateTime.parse('2026-11-10T12:00:00-05:00');
  setUpAll(() async => ws = await fixtureWorkspace());

  List<Issue> issues(List<ListRow> rows) => [
    for (final r in rows)
      if (r is IssueRow) r.issue,
  ];

  const own =
      '---\nid: NOPOD-001\ntitle: Renew the certificate\ntype: issue\nstatus: Triage\npriority: 0\n---\n\n'
      '# NOPOD-001 Renew the certificate\n\n**Priority:** None\n\n## Description\n\n## Log\n';

  /// The fixture with an issue in no pod.
  Future<Workspace> withOwn() async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    return buildWorkspace({
      for (final e in await fs.list()) e.path: (await fs.read(e.path))!,
      'Issues/NOPOD-001.md': own,
    });
  }

  test(
    'the Triage filter is every issue in the Triage status, in any list; without it they are listed with the rest',
    () {
      final triage = issues(listRows(ws, const IssueQuery(triage: true, groupBy: GroupBy.none), now));
      expect(triage.map((i) => i.id).toSet(), {
        for (final i in ws.issues.values)
          if (i.status == 'Triage') i.id,
      });
      expect(triage, isNotEmpty);
      final all = issues(listRows(ws, const IssueQuery(groupBy: GroupBy.none), now));
      expect(all.map((i) => i.podKey).toSet(), {'HAR', 'ORB'});
      expect(all.length, ws.issues.length);
      // A pod's list has its Triage issues too, and the chip counts them whatever else is filtered.
      final orb = issues(listRows(ws, const IssueQuery(pod: 'ORB', triage: true, groupBy: GroupBy.none), now));
      expect(orb.map((i) => i.id), ['ORB-018']);
      expect(triageCount(ws, const IssueQuery(pod: 'ORB', ready: true, hideClosed: true), now), 1);
      expect(triageCount(ws, const IssueQuery(), now), triage.length);
      expect(triageCount(ws, const IssueQuery(project: 'P-ORB-001'), now), 0);
      expect(const IssueQuery(triage: true).filtered, isTrue);
      expect(const IssueQuery(triage: true, ready: true, hideClosed: true).unfiltered.filtered, isFalse);
    },
  );

  test('the workspace\'s Issues: those in no pod always; the pods\' own and the projects\' as Settings says', () async {
    final w = await withOwn();
    Set<String> ids(IssueQuery q) => {for (final i in issues(listRows(w, q, now))) i.id};
    expect(ids(const IssueQuery()), w.issues.keys.toSet());
    expect(ids(const IssueQuery(projectIssues: false)), {
      for (final i in w.issues.values)
        if (i.projectId == null) i.id,
    });
    // A project's issues show under its pod's: without the pods', neither.
    expect(ids(const IssueQuery(podIssues: false)), {'NOPOD-001'});
    expect(ids(const IssueQuery(podIssues: false, projectIssues: true)), {'NOPOD-001'});
    // A pod's own list, a project's and Needs attention are not the workspace's: nothing is left out of them.
    expect(ids(const IssueQuery(pod: 'ORB', podIssues: false)), {
      for (final i in w.issues.values)
        if (i.podKey == 'ORB') i.id,
    });
    expect(ids(const IssueQuery(project: 'P-ORB-001', podIssues: false)), isNotEmpty);
  });

  test('by pod and project: the workspace\'s own first, then each pod by name with its projects under it', () async {
    final w = await withOwn();
    final rows = listRows(w, const IssueQuery(groupBy: GroupBy.place), now);
    final groups = rows.whereType<GroupRow>().toList();
    expect(groups.where((g) => g.depth == 0).map((g) => (g.label, g.pod)), [
      ('Workspace', noPodKey),
      ('Harbor', 'HAR'),
      ('Orbit', 'ORB'),
    ]);
    // A pod's count is all of its issues; each of its projects, set in under it, counts its own.
    for (final g in groups.where((g) => g.depth == 0)) {
      expect(g.count, w.issues.values.where((i) => i.podKey == g.pod).length, reason: g.label);
    }
    final projects = groups.where((g) => g.depth == 1).toList();
    expect(projects.map((g) => g.project), ['P-HAR-001', 'P-ORB-001', 'P-ORB-002']);
    for (final g in projects) {
      expect(g.label, '${g.project} ${w.project(g.project!)!.title}');
      expect(g.count, w.issues.values.where((i) => i.projectId == g.project).length);
    }
    // Under a pod: its own issues, then each project's. Every issue is listed once, under where it is.
    String? pod, project;
    final seen = <String>[];
    for (final r in rows) {
      if (r is GroupRow) {
        if (r.depth == 0) pod = r.pod;
        project = r.depth == 0 ? null : r.project;
      } else if (r is IssueRow) {
        expect((r.issue.podKey, r.issue.projectId), (pod, project), reason: r.issue.id);
        seen.add(r.issue.id);
      }
    }
    expect(seen.toSet().length, seen.length);
    expect(seen.length, w.issues.length);
    expect(groups.map((g) => g.key).toSet().length, groups.length);
    expect(groupLabel(GroupBy.place), 'Pod and project');
  });

  test('a folded group keeps its heading and hides what is under it; a folded pod hides its projects too', () async {
    final w = await withOwn();
    final rows = listRows(w, const IssueQuery(groupBy: GroupBy.place), now);
    expect(visibleRows(rows, const {}), same(rows));
    final orb = visibleRows(rows, const {'place:ORB'});
    expect(orb.whereType<IssueRow>().where((r) => r.issue.podKey == 'ORB'), isEmpty);
    expect(orb.whereType<GroupRow>().map((g) => g.key), isNot(contains('place:ORB/P-ORB-001')));
    expect(orb.whereType<GroupRow>().map((g) => g.key), contains('place:ORB'));
    expect(orb.whereType<IssueRow>().where((r) => r.issue.podKey == 'HAR'), isNotEmpty);
    // One project folded: its pod's own issues and its other projects still show.
    final one = visibleRows(rows, const {'place:ORB/P-ORB-001'});
    expect(one.whereType<IssueRow>().where((r) => r.issue.projectId == 'P-ORB-001'), isEmpty);
    expect(one.whereType<IssueRow>().where((r) => r.issue.projectId == 'P-ORB-002'), isNotEmpty);
    expect(one.whereType<IssueRow>().where((r) => r.issue.podKey == 'ORB' && r.issue.projectId == null), isNotEmpty);
    // Any grouping folds: by status, the Done group.
    final byStatus = listRows(w, const IssueQuery(pod: 'ORB'), now);
    final folded = visibleRows(byStatus, const {'status:Done'});
    expect(folded.whereType<IssueRow>().where((r) => r.issue.status == 'Done'), isEmpty);
    expect(folded.length, lessThan(byStatus.length));
  });

  test('grouped by pod: a group per pod, by name as the sidebar has them, each with its pod\'s key for the mark', () {
    final rows = listRows(ws, const IssueQuery(groupBy: GroupBy.pod), now);
    final groups = rows.whereType<GroupRow>().toList();
    expect(groups.map((g) => (g.label, g.pod)), [('Harbor', 'HAR'), ('Orbit', 'ORB')]);
    for (final g in groups) {
      expect(g.count, ws.issues.values.where((i) => i.podKey == g.pod).length);
      expect(g.status, isNull);
    }
    // Each group holds its own pod's issues only.
    String? pod;
    for (final r in rows) {
      if (r is GroupRow) pod = r.pod;
      if (r is IssueRow) expect(r.issue.podKey, pod, reason: r.issue.id);
    }
    expect(groupLabel(GroupBy.pod), 'Pod');
  });

  test('what a list leaves out while it hides closed issues, by status; and whether it has any issue at all', () {
    const orbit = IssueQuery(pod: 'ORB', hideClosed: true);
    final closed = ws.issues.values.where((i) => i.podKey == 'ORB' && i.isClosed).toList();
    expect(closed, isNotEmpty);
    expect(closedCounts(ws, orbit, now), {
      for (final s in const ['Done', 'Canceled'])
        if (closed.any((i) => i.status == s)) s: closed.where((i) => i.status == s).length,
    });
    // The same whether it hides them or shows them, and a filter that is on still applies.
    expect(closedCounts(ws, orbit.copyWith(hideClosed: false), now), closedCounts(ws, orbit, now));
    expect(closedCounts(ws, orbit.copyWith(triage: true), now), isEmpty);
    // Every filter off: a list whose filters hide everything still has issues; a project that is not there has none
    // of its own (it falls back to the workspace's, as the rows do).
    expect(hasIssues(ws, orbit.copyWith(triage: true, blocked: true), now), isTrue);
    expect(hasIssues(ws, const IssueQuery(pod: 'NOPE'), now), isFalse);
    expect(hasIssues(ws, const IssueQuery(pod: noPodKey), now), isFalse, reason: 'the fixture has none in no pod');
  });

  test('grouped by pod: the issues in no pod first, and a pod named as they are is a group of its own', () async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final w = buildWorkspace({
      for (final e in await fs.list()) e.path: (await fs.read(e.path))!,
      'Issues/NOPOD-001.md': own,
      'Pods/WSP/README.md':
          '---\ntype: pod\nid: WSP\nname: Workspace\nformat: 2\nstatuses:\n  - Triage\n---\n\n# Workspace (WSP)\n',
      'Pods/WSP/Issues/WSP-001.md': own.replaceAll('NOPOD-001', 'WSP-001'),
    });
    final groups = listRows(w, const IssueQuery(groupBy: GroupBy.pod), now).whereType<GroupRow>().toList();
    expect(groups.map((g) => (g.label, g.pod, g.count)).take(1), [('Workspace', noPodKey, 1)]);
    expect(groups.map((g) => (g.label, g.pod)).skip(1), [('Harbor', 'HAR'), ('Orbit', 'ORB'), ('Workspace', 'WSP')]);
    expect(groups.last.count, 1);
    expect(groups.map((g) => g.key).toSet(), hasLength(4), reason: 'each folds on its own');
  });

  test('the board over the workspace has its statuses and each pod\'s once, in workflow order, none unknown', () {
    final cols = boardColumns(ws, const IssueQuery(), now);
    final union = <String>{...ws.noPod.statuses, ...ws.pod('HAR')!.statuses, ...ws.pod('ORB')!.statuses};
    expect(cols.map((c) => c.status), union);
    expect(cols.every((c) => c.known), isTrue);
    expect(cols.expand((c) => c.issues).map((i) => i.podKey).toSet(), {'HAR', 'ORB'});
  });

  test('waiting: every issue with a waiting_on, whoever it names; none of the others', () {
    final waiting = issues(listRows(ws, const IssueQuery(waiting: true, groupBy: GroupBy.none), now));
    expect(waiting, isNotEmpty);
    expect(waiting.map((i) => i.id).toSet(), {
      for (final i in ws.issues.values)
        if (i.waitingOn.isNotEmpty) i.id,
    });
    expect(waiting.map((i) => i.id), contains('ORB-005'));
  });
}
