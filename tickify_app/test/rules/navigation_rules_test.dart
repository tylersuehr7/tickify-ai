import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Where things are in the app, decided from the workspace alone.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('the sidebar: Home and the workspace rows, then each team (by name) with Triage, Issues, Projects, Library', () {
    final rows = sidebarEntries(ws, problems: 2).map((e) => e.label).toList();
    expect(rows.take(6), ['Home', 'Needs attention', 'Agents', 'Library', 'Problems', 'Settings']);
    expect(rows.skip(6), [
      'Harbor',
      'Triage',
      'Issues',
      'Projects',
      'Library',
      'Orbit',
      'Triage',
      'Issues',
      'Projects',
      'Library',
    ]);
    expect(sidebarEntries(ws, problems: 2).firstWhere((e) => e.label == 'Problems').count, 2);
    final needs = sidebarEntries(ws).firstWhere((e) => e.label == 'Needs attention');
    expect(needs.count, ws.issues.values.where((i) => i.status == 'In Review').length);
  });

  test('an issue lives in its team\'s Projects, or in Triage while it is in the Triage view, else in Issues', () {
    expect(issueSection(ws, ws.issue('ORB-007')!), const TeamProjectsTarget('ORB'));
    final triage = ws.issues.values.firstWhere((i) => i.inTriage && i.teamKey == 'ORB');
    // Orbit has no Triage status, so a Triage-folder issue is in the Triage view while it is open.
    expect(ws.team('ORB')!.statuses, isNot(contains('Triage')));
    expect(inTriageView(ws.team('ORB')!, triage), !const {'Done', 'Canceled'}.contains(triage.status));
    expect(
      issueSection(ws, triage),
      inTriageView(ws.team('ORB')!, triage) ? const TriageTarget('ORB') : const TeamIssuesTarget('ORB'),
    );
  });

  test('which sidebar row a view belongs to', () {
    expect(sidebarSection(ws, const ProjectTarget('P-ORB-001')), const TeamProjectsTarget('ORB'));
    expect(sidebarSection(ws, const MilestoneTarget('P-ORB-001', 'M1')), const TeamProjectsTarget('ORB'));
    expect(sidebarSection(ws, const IssueTarget('ORB-007')), const TeamProjectsTarget('ORB'));
    expect(sidebarSection(ws, const DocTarget('Orbit/_Library/Vision.md')), const LibraryTarget('ORB'));
    expect(sidebarSection(ws, const DocTarget('Orbit/Resources/Old.md')), const LibraryTarget('ORB'));
    expect(sidebarSection(ws, const DocTarget('_Library/Notes.md')), const LibraryTarget());
    expect(sidebarSection(ws, const DocTarget('Orbit/Templates/Issue.md')), const SettingsTarget());
    expect(sidebarSection(ws, const SettingsTarget()), const SettingsTarget());
    expect(sidebarSection(null, const ProblemsTarget()), const ProblemsTarget());
  });

  test('a path opens as the page of what it is: an issue, a milestone, a project, else a document', () {
    expect(targetForPath(ws, ws.issue('ORB-007')!.path), const IssueTarget('ORB-007'));
    final p = ws.project('P-ORB-001')!;
    expect(targetForPath(ws, p.readme.path), const ProjectTarget('P-ORB-001'));
    expect(targetForPath(ws, p.milestones['M1']!.note.path), const MilestoneTarget('P-ORB-001', 'M1'));
    expect(targetForPath(ws, 'Orbit/_Library/Vision.md'), const DocTarget('Orbit/_Library/Vision.md'));
  });

  test('the project a view is in: a project, its milestone or one of its issues; nothing elsewhere', () {
    expect(projectInView(ws, const ProjectTarget('P-ORB-001'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const MilestoneTarget('P-ORB-001', 'M1'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const IssueTarget('ORB-007'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const TriageTarget('ORB')), isNull);
    expect(projectInView(ws, const WorkspaceTarget()), isNull);
  });
}
