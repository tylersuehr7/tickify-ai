import 'package:flutter/widgets.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import 'issue_list.dart';
import 'issue_page.dart';
import 'issue_query.dart';

/// The main area for each target. The workspace home is passed in; issue and milestone pages come later.
Widget Function(BuildContext, NavTarget) mainViews(WorkspaceController c, Nav nav, Widget Function() home) =>
    (context, target) => switch (target) {
      WorkspaceTarget() => home(),
      ProjectTarget(:final project) => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'project:$project',
        title: _projectTitle(c, project),
        query: IssueQuery(project: project),
      ),
      MilestoneTarget(:final project, :final milestone) => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'milestone:$project:$milestone',
        title: c.workspace?.project(project)?.milestones[milestone]?.title ?? milestone,
        query: IssueQuery(project: project, milestone: milestone),
      ),
      TriageTarget(:final team) => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'triage:$team',
        title: '${c.workspace?.team(team)?.name ?? team} · Triage',
        query: IssueQuery(triageTeam: team, groupBy: GroupBy.priority),
      ),
      IssueTarget(:final issue) => IssuePage(controller: c, nav: nav, id: issue),
    };

String _projectTitle(WorkspaceController c, String id) {
  final p = c.workspace?.project(id);
  return p == null ? id : '${p.id} ${p.title}';
}
