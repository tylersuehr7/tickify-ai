import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Where things are in the app, decided from the workspace alone.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('the sidebar: the workspace\'s views as tiles (Issues among them), then each pod (by name) with Issues, '
      'Projects, Library', () {
    final entries = sidebarEntries(ws, now: fixtureNow);
    final rows = entries.map((e) => e.label).toList();
    // Settings and Problems are at the foot. Triage is not a place: it is a status, and a filter of every Issues.
    expect(rows.take(5), ['Home', 'Issues', 'Library', 'Agents', 'Needs attention']);
    expect(entries.take(5).every((e) => e.tile && e.pod == null && e.reachable), isTrue);
    expect(entries.skip(5).any((e) => e.tile), isFalse);
    expect(rows.skip(5), ['Harbor', 'Issues', 'Projects', 'Library', 'Orbit', 'Issues', 'Projects', 'Library']);
    expect(rows, isNot(contains('Triage')));
    final needs = entries.firstWhere((e) => e.label == 'Needs attention');
    expect(needs.count, ws.issues.values.where((i) => i.status == 'In Review').length);
    expect(needs.badge, needs.count);
  });

  test('a tile says its name and what it counts; the Agents tile counts the claims live at the time given', () {
    final entries = sidebarEntries(ws, now: fixtureNow);
    SidebarEntry tile(String label) => entries.firstWhere((e) => e.tile && e.label == label);
    expect((tile('Agents').count, tile('Agents').badge), (2, 2));
    expect(sidebarTileTooltip(tile('Agents')), 'Agents · 2 working');
    expect(sidebarTileTooltip(tile('Issues')), 'Issues · 25 open, 1 in Triage');
    expect(sidebarTileTooltip(tile('Needs attention')), 'Needs attention · 3 in review');
    expect(sidebarTileTooltip(tile('Library')), 'Library · 1 document');
    expect(
      sidebarTileTooltip(
        sidebarEntries(ws, now: fixtureNow, libraryProjects: true).firstWhere((e) => e.tile && e.label == 'Library'),
      ),
      'Library · 2 documents',
    );
    expect(sidebarTileTooltip(tile('Home')), 'Home');
    // Only the Issues badge is the quiet kind: to sort, not waiting on you.
    expect(
      [
        for (final e in entries)
          if (e.quietBadge) e.label,
      ],
      ['Issues'],
    );
    // Long after, the claims have gone stale: nobody is working, and the tile says only its name.
    final later = sidebarEntries(ws, now: fixtureNow.add(const Duration(days: 30)));
    final agents = later.firstWhere((e) => e.label == 'Agents');
    expect((agents.count, agents.badge), (null, 0));
    expect(sidebarTileTooltip(agents), 'Agents');
    expect(sidebarTileTooltip(const SidebarEntry('Issues', WorkspaceIssuesTarget(), count: 0, badge: 0)), 'Issues');
    expect(
      sidebarTileTooltip(const SidebarEntry('Issues', WorkspaceIssuesTarget(), count: 4, badge: 0)),
      'Issues · 4 open',
    );
  });

  test('the workspace\'s Issues counts what it lists and is open; its badge, how many of those are in Triage', () {
    SidebarEntry issues({bool pods = true, bool projects = true}) => sidebarEntries(
      ws,
      now: fixtureNow,
      issuesPods: pods,
      issuesProjects: projects,
    ).firstWhere((e) => e.tile && e.label == 'Issues');
    final all = issues();
    expect(all.target, const WorkspaceIssuesTarget());
    expect(all.count, ws.issues.values.where((i) => !i.isClosed).length);
    expect(all.badge, ws.issues.values.where((i) => i.inTriage).length);
    expect(all.badge, greaterThan(0));
    // A pod's row counts its open issues, those in Triage among them.
    final orb = sidebarEntries(ws, now: fixtureNow).firstWhere((e) => e.target == const PodIssuesTarget('ORB'));
    expect(orb.count, ws.issues.values.where((i) => i.podKey == 'ORB' && !i.isClosed).length);
    // Settings › Issues: without the projects' issues only the pods' own are counted; without the pods', none of
    // the fixture's (it has no issue in no pod).
    expect(issues(projects: false).count, ws.issues.values.where((i) => i.projectId == null && !i.isClosed).length);
    expect(issues(pods: false).count, 0);
    expect(issues(pods: false).badge, 0);
    expect(inWorkspaceIssues(ws.issue('ORB-007')!, pods: true, projects: false), isFalse);
    expect(inWorkspaceIssues(ws.issue('ORB-018')!, pods: true, projects: false), isTrue);
    // It is its own place in the sidebar; an issue belongs to its pod, however it was reached.
    expect(sidebarSection(ws, const WorkspaceIssuesTarget()), const WorkspaceIssuesTarget());
    expect(sidebarSection(ws, const IssueTarget('ORB-018')), const PodIssuesTarget('ORB'));
  });

  test('Issues is there with one pod, and with none: a workspace needs no pod to have issues', () async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    final one = buildWorkspace({
      for (final e in files.entries)
        if (!e.key.startsWith('Pods/HAR/')) e.key: e.value,
    });
    expect(one.pods.keys, ['ORB']);
    expect(sidebarEntries(one, now: fixtureNow).map((e) => e.label), [
      'Home', 'Issues', 'Library', 'Agents', 'Needs attention', //
      'Orbit', 'Issues', 'Projects', 'Library',
    ]);
    final none = buildWorkspace({
      for (final e in files.entries)
        if (!e.key.startsWith('Pods/')) e.key: e.value,
      'Issues/NOPOD-001.md':
          '---\nid: NOPOD-001\ntitle: Renew the certificate\ntype: issue\nstatus: Triage\n'
          'priority: 0\n---\n\n# NOPOD-001 Renew the certificate\n\n**Priority:** None\n\n## Description\n\n## Log\n',
    });
    expect(none.pods, isEmpty);
    final rows = sidebarEntries(none, now: fixtureNow);
    expect(rows.map((e) => e.label), ['Home', 'Issues', 'Library', 'Agents', 'Needs attention']);
    final issues = rows.firstWhere((e) => e.label == 'Issues');
    expect((issues.count, issues.badge), (1, 1));
    // An issue in no pod lives in the workspace's Issues.
    expect(issueSection(none, none.issue('NOPOD-001')!), const WorkspaceIssuesTarget());
    expect(sidebarSection(none, const IssueTarget('NOPOD-001')), const WorkspaceIssuesTarget());
    expect(targetExists(none, const IssueTarget('NOPOD-001')), isTrue);
    // The workspace is not a pod: it has no pod pages.
    expect(targetExists(none, const PodIssuesTarget(noPodKey)), isFalse);
  });

  test('an issue lives in its pod\'s Projects; with no project, in its pod\'s Issues, whatever its status', () {
    expect(issueSection(ws, ws.issue('ORB-007')!), const PodProjectsTarget('ORB'));
    // Every pod has the Triage status. ORB-018 (no project) is in it; ORB-019 (no project) is Todo.
    expect(ws.pod('ORB')!.statuses, contains('Triage'));
    final triage = ws.issue('ORB-018')!, loose = ws.issue('ORB-019')!;
    expect((triage.projectId, triage.inTriage), (null, true));
    expect((loose.projectId, loose.inTriage), (null, false));
    expect(issueSection(ws, triage), const PodIssuesTarget('ORB'));
    expect(issueSection(ws, loose), const PodIssuesTarget('ORB'));
  });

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
    expect(projectInView(ws, const PodIssuesTarget('ORB')), isNull);
    expect(projectInView(ws, const WorkspaceTarget()), isNull);
  });

  test('every view has a path: its folder or file as it is on disk; steps that are views go there', () {
    expect(viewPath(ws, const WorkspaceTarget()), '');
    expect(viewPath(ws, const NeedsAttentionTarget()), '');
    expect(viewPath(ws, const SettingsTarget()), '');
    expect(viewPath(ws, const WorkspaceIssuesTarget()), '');
    expect(viewPath(ws, const PodIssuesTarget('ORB')), 'Pods/ORB');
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
    // An issue's Issues folder is a step too: its pod's Issues or its project, or what the page says.
    expect(steps('Pods/ORB/Issues/ORB-019.md'), 'Pods / ORB* / Issues* / ORB-019');
    expect(pathSteps(ws, 'Pods/ORB/Issues/ORB-019.md', workspaceName: 'v')[2].target, const PodIssuesTarget('ORB'));
    expect(
      pathSteps(
        ws,
        'Pods/ORB/Issues/ORB-018.md',
        workspaceName: 'v',
        targets: const {'Pods/ORB/Issues': PodProjectsTarget('ORB')},
      )[2].target,
      const PodProjectsTarget('ORB'),
    );
    // The workspace's own issues are in its Issues folder, which leads to its Issues.
    expect(steps('Issues/NOPOD-001.md'), 'Issues* / NOPOD-001');
    expect(pathSteps(ws, 'Issues/NOPOD-001.md', workspaceName: 'v')[0].target, const WorkspaceIssuesTarget());
    // Issues is a view, not a folder: one more step after its pod's path (or the workspace's).
    expect(viewStep(const PodIssuesTarget('ORB')), 'Issues');
    expect(viewStep(const WorkspaceIssuesTarget()), 'Issues');
    expect(viewStep(const PodProjectsTarget('ORB')), isNull);
    String withView(String path, String view) => pathSteps(
      ws,
      path,
      workspaceName: 'vault',
      view: view,
    ).map((s) => '${s.label}${s.target == null ? '' : '*'}').join(' / ');
    expect(withView('Pods/ORB', 'Issues'), 'Pods / ORB* / Issues');
    expect(withView('', 'Issues'), 'vault / Issues');
  });

  test('a tab is called by its view (and pod), an issue\'s ID and title, a project\'s title, a document\'s name', () {
    String title(NavTarget at) => tabTitle(ws, at);
    expect(title(const WorkspaceTarget()), 'Home');
    expect(title(const PodIssuesTarget('ORB')), 'Issues · ORB');
    expect(title(const WorkspaceIssuesTarget()), 'Issues');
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
      WorkspaceIssuesTarget(),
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
    expect(encodeTarget(const WorkspaceIssuesTarget()), 'issues');
    expect(decodeTarget('issues:'), isNull);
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
