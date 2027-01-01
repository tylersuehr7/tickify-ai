import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../agents/agents_page.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../documents/document_page.dart';
import '../issues/issue_list.dart';
import '../issues/issue_page.dart';
import '../issues/issue_query.dart';
import '../issues/issue_quick_add.dart';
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
      PodProjectsTarget(:final pod) => ProjectsPage(repository: c, nav: nav, pod: pod),
      LibraryTarget(:final pod) => LibraryPage(key: ValueKey('library-page-$pod'), repository: c, nav: nav, pod: pod),
      AgentsTarget() => AgentsPage(repository: c, nav: nav),
      MilestoneTarget(:final project, :final milestone) => MilestonePage(
        repository: c,
        nav: nav,
        project: project,
        milestone: milestone,
      ),
      PodIssuesTarget(:final pod) => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'issues:$pod',
        title: 'Issues',
        subtitle: (n) => '${c.workspace?.pod(pod)?.name ?? pod} · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [_NewIssueButton(c)],
        query: IssueQuery(pod: pod),
        header: IssueQuickAdd(key: ValueKey('quick-add-$pod'), repository: c, nav: nav, pod: pod),
      ),
      // The workspace's own issues, then (as Settings › Issues says) each pod's and each project's below them.
      AllIssuesTarget() => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'issues:*',
        title: 'Issues',
        subtitle: (n) => 'Workspace · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [_NewIssueButton(c)],
        query: IssueQuery(
          groupBy: GroupBy.place,
          podIssues: nav.memory.issuesShowPods,
          projectIssues: nav.memory.issuesShowProjects,
        ),
        header: IssueQuickAdd(key: const ValueKey('quick-add-workspace'), repository: c, nav: nav, pod: noPodKey),
        showPod: true,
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

/// "New issue" at the right of a list's title (the same as pressing C).
class _NewIssueButton extends StatelessWidget {
  const _NewIssueButton(this.repository);
  final WorkspaceRepository repository;

  @override
  Widget build(BuildContext context) => TButton(
    'New issue',
    kind: ButtonKind.primary,
    shortcut: 'C',
    onPressed: (repository.workspace?.info.writable ?? false) ? ShellCommands.of(context)?.newIssue : null,
  );
}
