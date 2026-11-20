import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Lists over every pod: what they hold, grouped by pod, and their board.
void main() {
  late Workspace ws;
  final now = DateTime.parse('2026-11-10T12:00:00-05:00');
  setUpAll(() async => ws = await fixtureWorkspace());

  List<Issue> issues(List<ListRow> rows) => [
    for (final r in rows)
      if (r is IssueRow) r.issue,
  ];

  test('Triage over all pods is every issue in the Triage status; Issues, every issue past it', () {
    final triage = issues(listRows(ws, const IssueQuery(statuses: {'Triage'}, groupBy: GroupBy.none), now));
    expect(triage.map((i) => i.id).toSet(), {
      for (final i in ws.issues.values)
        if (i.status == 'Triage') i.id,
    });
    final all = issues(listRows(ws, const IssueQuery(excludeStatuses: {'Triage'}, groupBy: GroupBy.none), now));
    expect(all.map((i) => i.podKey).toSet(), {'HAR', 'ORB'});
    expect(all.length, ws.issues.values.where((i) => i.status != 'Triage').length);
  });

  test('grouped by pod: a group per pod, by name as the sidebar has them, each with its pod\'s key for the mark', () {
    final rows = listRows(ws, const IssueQuery(excludeStatuses: {'Triage'}, groupBy: GroupBy.pod), now);
    final groups = rows.whereType<GroupRow>().toList();
    expect(groups.map((g) => (g.label, g.pod)), [('Harbor', 'HAR'), ('Orbit', 'ORB')]);
    for (final g in groups) {
      expect(g.count, ws.issues.values.where((i) => i.podKey == g.pod && i.status != 'Triage').length);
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

  test('the board over all pods has each pod\'s statuses once, in workflow order, none unknown', () {
    final cols = boardColumns(ws, const IssueQuery(excludeStatuses: {'Triage'}), now);
    final union = <String>{...ws.pod('HAR')!.statuses, ...ws.pod('ORB')!.statuses};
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
