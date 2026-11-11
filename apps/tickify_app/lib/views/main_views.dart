import 'package:flutter/widgets.dart';

import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_page.dart';
import 'empty_scene.dart';
import 'issue_list.dart';
import 'issue_page.dart';
import 'issue_query.dart';
import 'milestone_page.dart';
import 'problems_view.dart';
import 'project_page.dart';
import 'projects_page.dart';
import 'resources_view.dart';
import 'settings_page.dart';
import 'shell_scope.dart';
import 'triage_quick_add.dart';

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
        title: 'Triage',
        subtitle: (n) => '${c.workspace?.team(team)?.name ?? team} · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [
          Builder(
            builder: (context) => TButton(
              'New issue',
              kind: ButtonKind.primary,
              shortcut: 'C',
              onPressed: (c.workspace?.info.writable ?? false) ? ShellCommands.of(context)?.newIssue : null,
            ),
          ),
        ],
        query: IssueQuery(triageTeam: team, groupBy: GroupBy.none, triageStatusOnly: true),
        header: TriageQuickAdd(key: ValueKey('quick-add-$team'), controller: c, team: team),
        showCreated: true,
        filters: false,
        empty: const EmptyScene(
          key: ValueKey('triage-empty'),
          kind: SceneKind.triage,
          title: 'Triage is clear',
          message: 'New issues land here first. Add one above, or press C, then sort it into a project.',
        ),
      ),
      TeamIssuesTarget(:final team) => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'issues:$team',
        title: 'Issues',
        subtitle: (n) => '${c.workspace?.team(team)?.name ?? team} · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [
          Builder(
            builder: (context) => TButton(
              'New issue',
              kind: ButtonKind.primary,
              shortcut: 'C',
              onPressed: (c.workspace?.info.writable ?? false) ? ShellCommands.of(context)?.newIssue : null,
            ),
          ),
        ],
        query: IssueQuery(team: team, excludeStatuses: const {'Triage'}),
      ),
      IssueTarget(:final issue) => IssuePage(controller: c, nav: nav, id: issue),
      DocTarget(:final path) => DocPage(controller: c, nav: nav, path: path),
      ProblemsTarget() => ProblemsView(controller: c, nav: nav),
      SettingsTarget() => SettingsPage(controller: c, nav: nav),
      NeedsAttentionTarget() => IssueList(
        controller: c,
        nav: nav,
        viewKey: 'needs-attention',
        title: 'Needs attention',
        subtitle: (n) => '$n in review · finished, waiting on you',
        query: const IssueQuery(statuses: {'In Review'}, groupBy: GroupBy.project),
        filters: false,
        empty: const EmptyScene(
          key: ValueKey('attention-empty'),
          kind: SceneKind.rest,
          title: 'Nothing waiting on you',
          message: 'When an agent finishes an issue and moves it to In Review, it lands here for you to check.',
        ),
      ),
    };

/// A team's documents: what lives in its `Resources/`. A project's documents are on the project's own Resources tab;
/// projects, milestones and issues are never listed here.
Widget _teamResources(WorkspaceController c, Nav nav, String key) {
  final ws = c.workspace, team = ws?.team(key);
  if (ws == null || team == null) return const SizedBox.shrink();
  return ResourcesView(
    controller: c,
    nav: nav,
    title: 'Resources',
    subtitle: team.name,
    createFolder: '${team.folder}/Resources',
    groups: [DocGroup('', '${team.folder}/Resources')],
  );
}
