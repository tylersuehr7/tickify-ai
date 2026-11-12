import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/settings/settings_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// The workflow lists as Settings edits them.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('a new status goes before the closing ones', () {
    expect(insertStatusAt(['Backlog', 'Todo', 'Done', 'Canceled']), 2);
    expect(insertStatusAt(['Backlog', 'Completed', 'Live']), 1);
    expect(insertStatusAt(['A', 'B']), 2);
  });

  test('each kind reads its own list and counts its own uses', () {
    final team = ws.team('ORB')!;
    expect(statusesOf(team, StatusKind.issue), team.statuses);
    expect(statusesOf(team, StatusKind.project), team.projectStatuses);
    expect(statusesOf(team, StatusKind.milestone), team.milestoneStatuses);
    final issues = statusUseCounts(ws, team, StatusKind.issue);
    expect(issues['Todo'], ws.issues.values.where((i) => i.teamKey == 'ORB' && i.status == 'Todo').length);
    expect(issues.values.fold(0, (a, b) => a + b), ws.issues.values.where((i) => i.teamKey == 'ORB').length);
    final milestones = statusUseCounts(ws, team, StatusKind.milestone);
    expect(milestones['In Progress'], 3);
    expect(labelUseCount(ws, team, 'core', forProjects: false), greaterThan(0));
    expect(labelUseCount(ws, team, 'core', forProjects: true), 0);
  });
}
