import 'package:flutter/widgets.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_page.dart';
import 'issue_list.dart';
import 'issue_page.dart';
import 'issue_query.dart';
import 'milestone_page.dart';
import 'problems_view.dart';
import 'project_page.dart';
import 'projects_page.dart';
import 'resources_view.dart';

/// The main area for each target. The workspace home is passed in; issue and milestone pages come later.
Widget Function(BuildContext, NavTarget) mainViews(WorkspaceController c, Nav nav, Widget Function() home) =>
    (context, target) => switch (target) {
      WorkspaceTarget() => home(),
      ProjectTarget(:final project) => ProjectPage(controller: c, nav: nav, project: project),
      TeamProjectsTarget(:final team) => ProjectsPage(controller: c, nav: nav, team: team),
      TeamResourcesTarget(:final team) => _teamResources(c, nav, team),
      MilestoneTarget(:final project, :final milestone) => MilestonePage(
        controller: c,
        nav: nav,
        project: project,
        milestone: milestone,
      ),
      TriageTarget(:final team) => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'triage:$team',
        title: '${c.workspace?.team(team)?.name ?? team} · Triage',
        query: IssueQuery(triageTeam: team, groupBy: GroupBy.priority),
      ),
      IssueTarget(:final issue) => IssuePage(controller: c, nav: nav, id: issue),
      DocTarget(:final path) => DocPage(controller: c, nav: nav, path: path),
      ProblemsTarget() => ProblemsView(controller: c, nav: nav),
    };

/// A team's documents: its own `Resources/`, then each project's, grouped.
Widget _teamResources(WorkspaceController c, Nav nav, String key) {
  final ws = c.workspace, team = ws?.team(key);
  if (ws == null || team == null) return const SizedBox.shrink();
  return ResourcesView(
    controller: c,
    nav: nav,
    title: 'Resources',
    subtitle: '${team.name} · documents',
    createFolder: '${team.folder}/Resources',
    groups: [
      DocGroup(team.name, '${team.folder}/Resources'),
      for (final p in ws.projects.values.where((p) => p.teamKey == key)) DocGroup('${p.id} ${p.title}', p.folder),
    ],
  );
}
