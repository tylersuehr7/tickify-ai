import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Where things are in the app, decided from the workspace alone.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('the sidebar: Home and the workspace rows, All Pods, then each pod (by name) with Triage, Issues, Projects, '
      'Library', () {
    final rows = sidebarEntries(ws).map((e) => e.label).toList();
    expect(rows.take(4), ['Home', 'Needs attention', 'Agents', 'Library']); // Settings and Problems are at the foot
    expect(rows.skip(4).take(2), ['Triage', 'Issues']); // All Pods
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
    final needs = sidebarEntries(ws).firstWhere((e) => e.label == 'Needs attention');
    expect(needs.count, ws.issues.values.where((i) => i.status == 'In Review').length);
  });

  test('All Pods: Triage and Issues over every pod, counted as the pods\' own rows are, together', () {
    final all = sidebarEntries(ws).where((e) => e.allPods).toList();
    expect(all.map((e) => (e.label, e.target, e.pod, e.depth)), [
      ('Triage', const AllTriageTarget(), null, 1),
      ('Issues', const AllIssuesTarget(), null, 1),
    ]);
    int sum(String label) =>
        sidebarEntries(ws).where((e) => e.pod != null && e.label == label).fold(0, (n, e) => n + e.count!);
    expect(all[0].count, sum('Triage'));
    expect(all[0].count, ws.issues.values.where((i) => i.status == 'Triage').length);
    expect(all[1].count, sum('Issues'));
    expect(all[1].count, greaterThan(0));
    // The keyboard stops on them, and they are their own rows in the sidebar.
    expect(all.every((e) => e.reachable), isTrue);
    expect(sidebarSection(ws, const AllTriageTarget()), const AllTriageTarget());
    expect(sidebarSection(ws, const AllIssuesTarget()), const AllIssuesTarget());
    // An issue belongs to its pod, however it was reached.
    expect(sidebarSection(ws, const IssueTarget('ORB-018')), const TriageTarget('ORB'));
  });

  test('All Pods is left out with fewer than two pods: it would repeat the pod\'s own rows', () async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final one = buildWorkspace({
      for (final e in await fs.list())
        if (!e.path.startsWith('Pods/HAR/')) e.path: (await fs.read(e.path))!,
    });
    expect(one.pods.keys, ['ORB']);
    final rows = sidebarEntries(one);
    expect(rows.where((e) => e.allPods), isEmpty);
    expect(rows.map((e) => e.label), [
      'Home', 'Needs attention', 'Agents', 'Library', //
      'Orbit', 'Triage', 'Issues', 'Projects', 'Library',
    ]);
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

  test('every view has a path: its folder or file as it is on disk; steps that are views go there', () {
    expect(viewPath(ws, const WorkspaceTarget()), '');
    expect(viewPath(ws, const NeedsAttentionTarget()), '');
    expect(viewPath(ws, const SettingsTarget()), '');
    expect(viewPath(ws, const AllIssuesTarget()), 'Pods');
    expect(viewPath(ws, const TriageTarget('ORB')), 'Pods/ORB');
    expect(viewPath(ws, const PodProjectsTarget('ORB')), 'Pods/ORB/Projects');
    expect(viewPath(ws, const LibraryTarget()), 'Library');
    expect(viewPath(ws, const LibraryTarget('HAR')), 'Pods/HAR/Library');
    expect(viewPath(ws, const ProjectTarget('P-ORB-001')), 'Pods/ORB/Projects/P-ORB-001');
    expect(viewPath(ws, const IssueTarget('ORB-007')), isNull); // its page shows its file

    String steps(String path) =>
        pathSteps(ws, path, workspaceName: 'vault').map((s) => '${s.label}${s.target == null ? '' : '*'}').join(' / ');
    expect(steps(''), 'vault');
    // IDs, as on disk, never names; the file without .md.
    expect(
      steps('Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md'),
      'Pods / ORB* / Projects* / P-ORB-001* / Issues* / ORB-007',
    );
    expect(steps('Pods/ORB/Library/Vision.md'), 'Pods / ORB* / Library* / Vision');
    expect(steps('Library/Notes/Plan.md'), 'Library* / Notes / Plan');
    expect(steps('Pods/ORB/Projects'), 'Pods / ORB* / Projects');
    final toProject = pathSteps(ws, 'Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M1.md', workspaceName: 'v')[3];
    expect(toProject.target, const ProjectTarget('P-ORB-001'));
    // An issue's Issues folder is a step too: its pod's Issues, its project, or Triage when the page says so.
    expect(steps('Pods/ORB/Issues/ORB-019.md'), 'Pods / ORB* / Issues* / ORB-019');
    expect(pathSteps(ws, 'Pods/ORB/Issues/ORB-019.md', workspaceName: 'v')[2].target, const PodIssuesTarget('ORB'));
    expect(
      pathSteps(
        ws,
        'Pods/ORB/Issues/ORB-018.md',
        workspaceName: 'v',
        targets: const {'Pods/ORB/Issues': TriageTarget('ORB')},
      )[2].target,
      const TriageTarget('ORB'),
    );
    // Triage and Issues are views, not folders: one more step after their pod's path.
    expect(viewStep(const TriageTarget('ORB')), 'Triage');
    expect(viewStep(const AllIssuesTarget()), 'Issues');
    expect(viewStep(const PodProjectsTarget('ORB')), isNull);
    String withView(String path, String view) => pathSteps(
      ws,
      path,
      workspaceName: 'vault',
      view: view,
    ).map((s) => '${s.label}${s.target == null ? '' : '*'}').join(' / ');
    expect(withView('Pods/ORB', 'Triage'), 'Pods / ORB* / Triage');
    expect(withView('Pods', 'Issues'), 'Pods / Issues');
  });

  test('a tab is called by its view (and pod), an issue\'s ID and title, a project\'s title, a document\'s name', () {
    String title(NavTarget at) => tabTitle(ws, at);
    expect(title(const WorkspaceTarget()), 'Home');
    expect(title(const TriageTarget('ORB')), 'Triage · ORB');
    expect(title(const AllIssuesTarget()), 'Issues · All pods');
    expect(title(const LibraryTarget()), 'Library');
    expect(title(const LibraryTarget('HAR')), 'Library · HAR');
    expect(title(const IssueTarget('ORB-010')), 'ORB-010 Writers');
    expect(title(const IssueTarget('ORB-999')), 'ORB-999');
    expect(title(const ProjectTarget('P-ORB-001')), ws.project('P-ORB-001')!.title);
    expect(title(const MilestoneTarget('P-ORB-001', 'M1')), 'M1 ${ws.project('P-ORB-001')!.milestones['M1']!.title}');
    expect(title(const DocTarget('Pods/ORB/Library/Vision.md')), 'Vision');
  });

  test('a target goes to another window as text and comes back the same; what is not there is told apart', () {
    const all = <NavTarget>[
      WorkspaceTarget(),
      NeedsAttentionTarget(),
      AgentsTarget(),
      ProblemsTarget(),
      SettingsTarget(),
      AllTriageTarget(),
      AllIssuesTarget(),
      TriageTarget('ORB'),
      PodIssuesTarget('ORB'),
      PodProjectsTarget('HAR'),
      LibraryTarget(),
      LibraryTarget('ORB'),
      ProjectTarget('P-ORB-001'),
      MilestoneTarget('P-ORB-001', 'M1'),
      IssueTarget('ORB-007'),
      DocTarget('Pods/ORB/Library/A folder/Vision: one.md'),
    ];
    for (final at in all) {
      expect(decodeTarget(encodeTarget(at)), at, reason: encodeTarget(at));
    }
    expect(decodeTarget('nowhere'), isNull);
    expect(decodeTarget('issue:'), isNull);
    expect(decodeTarget('milestone:P-ORB-001'), isNull);
    expect(targetExists(ws, const IssueTarget('ORB-007')), isTrue);
    expect(targetExists(ws, const IssueTarget('ORB-999')), isFalse);
    expect(targetExists(ws, const MilestoneTarget('P-ORB-001', 'M9')), isFalse);
    expect(targetExists(ws, const DocTarget('Library/Nope.md')), isFalse);
    expect(targetExists(ws, const LibraryTarget('NOPE')), isFalse);
    expect(targetExists(ws, const AgentsTarget()), isTrue);
  });
}
