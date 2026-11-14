import 'package:flutter/widgets.dart';

import '../agents/agents_page.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../documents/document_page.dart';
import '../documents/documents_view.dart';
import '../issues/issue_list.dart';
import '../issues/issue_page.dart';
import '../issues/issue_query.dart';
import '../issues/triage_quick_add.dart';
import '../library/library_page.dart';
import '../problems/problems_page.dart';
import '../projects/milestone_page.dart';
import '../projects/project_page.dart';
import '../projects/projects_page.dart';
import '../settings/settings_page.dart';
import 'nav.dart';
import 'shell_scope.dart';

/// The main area for each target. The workspace home is passed in; issue and milestone pages come later.
Widget Function(BuildContext, NavTarget) mainViews(WorkspaceRepository c, Nav nav, Widget Function() home) =>
    (context, target) => switch (target) {
      WorkspaceTarget() => home(),
      ProjectTarget(:final project) => ProjectPage(repository: c, nav: nav, project: project),
      TeamProjectsTarget(:final team) => ProjectsPage(repository: c, nav: nav, team: team),
      TeamDocumentsTarget(:final team) => _teamDocuments(c, nav, team),
      LibraryTarget() => LibraryPage(repository: c, nav: nav),
      AgentsTarget() => AgentsPage(repository: c, nav: nav),
      MilestoneTarget(:final project, :final milestone) => MilestonePage(
        repository: c,
        nav: nav,
        project: project,
        milestone: milestone,
      ),
      TriageTarget(:final team) => IssueList(
        repository: c,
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
        header: TriageQuickAdd(key: ValueKey('quick-add-$team'), repository: c, nav: nav, team: team),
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
        repository: c,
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
      IssueTarget(:final issue) => IssuePage(repository: c, nav: nav, id: issue),
      DocTarget(:final path) => DocPage(repository: c, nav: nav, path: path),
      ProblemsTarget() => ProblemsView(repository: c, nav: nav),
      SettingsTarget() => SettingsPage(repository: c, nav: nav),
      NeedsAttentionTarget() => IssueList(
        repository: c,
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
Widget _teamDocuments(WorkspaceRepository c, Nav nav, String key) {
  final ws = c.workspace, team = ws?.team(key);
  if (ws == null || team == null) return const SizedBox.shrink();
  return DocumentsView(
    repository: c,
    nav: nav,
    title: 'Documents',
    subtitle: team.name,
    createFolder: '${team.folder}/Resources',
    groups: [DocGroup('', '${team.folder}/Resources')],
  );
}
