import 'package:flutter/widgets.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_page.dart';
import 'issue_list.dart';
import 'issue_page.dart';
import 'issue_query.dart';
import 'milestone_page.dart';
import 'problems_view.dart';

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

String _projectTitle(WorkspaceController c, String id) {
  final p = c.workspace?.project(id);
  return p == null ? id : '${p.id} ${p.title}';
}
