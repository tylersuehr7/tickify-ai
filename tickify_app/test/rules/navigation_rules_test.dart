import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Where things are in the app, decided from the workspace alone.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('the sidebar: Home and the workspace rows, then each pod (by name) with Triage, Issues, Projects, Library', () {
    final rows = sidebarEntries(ws).map((e) => e.label).toList();
    expect(rows.take(4), ['Home', 'Needs attention', 'Agents', 'Library']); // Settings and Problems are at the foot
    expect(rows.skip(4), [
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
    final needs = sidebarEntries(ws).firstWhere((e) => e.label == 'Needs attention');
    expect(needs.count, ws.issues.values.where((i) => i.status == 'In Review').length);
  });

  test(
    'an issue lives in its pod\'s Projects; with no project, in Triage while its status is Triage, else in Issues',
    () {
      expect(issueSection(ws, ws.issue('ORB-007')!), const PodProjectsTarget('ORB'));
      // Every pod has the Triage status. ORB-018 (no project) is in it; ORB-019 (no project) is Todo.
      expect(ws.pod('ORB')!.statuses, contains('Triage'));
      final triage = ws.issue('ORB-018')!, loose = ws.issue('ORB-019')!;
      expect((triage.projectId, triage.inTriage), (null, true));
      expect((loose.projectId, loose.inTriage), (null, false));
      expect(inTriageView(ws.pod('ORB')!, triage), isTrue);
      expect(inTriageView(ws.pod('ORB')!, loose), isFalse);
      expect(issueSection(ws, triage), const TriageTarget('ORB'));
      expect(issueSection(ws, loose), const PodIssuesTarget('ORB'));
    },
  );

  test('which sidebar row a view belongs to', () {
    expect(sidebarSection(ws, const ProjectTarget('P-ORB-001')), const PodProjectsTarget('ORB'));
    expect(sidebarSection(ws, const MilestoneTarget('P-ORB-001', 'M1')), const PodProjectsTarget('ORB'));
    expect(sidebarSection(ws, const IssueTarget('ORB-007')), const PodProjectsTarget('ORB'));
    expect(sidebarSection(ws, const DocTarget('Pods/ORB/Library/Vision.md')), const LibraryTarget('ORB'));
    expect(sidebarSection(ws, const DocTarget('Library/Notes.md')), const LibraryTarget());
    expect(sidebarSection(ws, const DocTarget('.templates/Issue.md')), const SettingsTarget());
    expect(sidebarSection(ws, const SettingsTarget()), const SettingsTarget());
    expect(sidebarSection(null, const ProblemsTarget()), const ProblemsTarget());
  });

  test('a path opens as the page of what it is: an issue, a milestone, a project, else a document', () {
    expect(targetForPath(ws, ws.issue('ORB-007')!.path), const IssueTarget('ORB-007'));
    final p = ws.project('P-ORB-001')!;
    expect(targetForPath(ws, p.readme.path), const ProjectTarget('P-ORB-001'));
    expect(targetForPath(ws, p.milestones['M1']!.note.path), const MilestoneTarget('P-ORB-001', 'M1'));
    expect(targetForPath(ws, 'Pods/ORB/Library/Vision.md'), const DocTarget('Pods/ORB/Library/Vision.md'));
  });

  test('the project a view is in: a project, its milestone or one of its issues; nothing elsewhere', () {
    expect(projectInView(ws, const ProjectTarget('P-ORB-001'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const MilestoneTarget('P-ORB-001', 'M1'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const IssueTarget('ORB-007'))?.id, 'P-ORB-001');
    expect(projectInView(ws, const TriageTarget('ORB')), isNull);
    expect(projectInView(ws, const WorkspaceTarget()), isNull);
  });
}
