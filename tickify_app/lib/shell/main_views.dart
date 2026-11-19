import 'package:flutter/widgets.dart';

import '../agents/agents_page.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../documents/document_page.dart';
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
      PodProjectsTarget(:final pod) => ProjectsPage(repository: c, nav: nav, pod: pod),
      LibraryTarget(:final pod) => LibraryPage(key: ValueKey('library-page-$pod'), repository: c, nav: nav, pod: pod),
      AgentsTarget() => AgentsPage(repository: c, nav: nav),
      MilestoneTarget(:final project, :final milestone) => MilestonePage(
        repository: c,
        nav: nav,
        project: project,
        milestone: milestone,
      ),
      TriageTarget(:final pod) => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'triage:$pod',
        title: 'Triage',
        subtitle: (n) => '${c.workspace?.pod(pod)?.name ?? pod} · $n ${n == 1 ? 'issue' : 'issues'}',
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
        query: IssueQuery(triagePod: pod, groupBy: GroupBy.none, triageStatusOnly: true),
        header: TriageQuickAdd(key: ValueKey('quick-add-$pod'), repository: c, nav: nav, pod: pod),
        showCreated: true,
        filters: false,
        empty: const EmptyScene(
          key: ValueKey('triage-empty'),
          kind: SceneKind.triage,
          title: 'Triage is clear',
          message: 'New issues land here first. Add one above, or press C, then sort it into a project.',
        ),
      ),
      PodIssuesTarget(:final pod) => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'issues:$pod',
        title: 'Issues',
        subtitle: (n) => '${c.workspace?.pod(pod)?.name ?? pod} · $n ${n == 1 ? 'issue' : 'issues'}',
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
        query: IssueQuery(pod: pod, excludeStatuses: const {'Triage'}),
      ),
      AllTriageTarget() => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'triage:*',
        title: 'Triage',
        subtitle: (n) => 'All pods · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [_NewIssueButton(c)],
        query: const IssueQuery(statuses: {'Triage'}, groupBy: GroupBy.pod),
        showPod: true,
        showCreated: true,
        filters: false,
        empty: const EmptyScene(
          key: ValueKey('triage-empty'),
          kind: SceneKind.triage,
          title: 'Triage is clear',
          message: 'New issues land here first, from every pod. Press C to add one, then sort it into a project.',
        ),
      ),
      AllIssuesTarget() => IssueList(
        repository: c,
        nav: nav,
        viewKey: 'issues:*',
        title: 'Issues',
        subtitle: (n) => 'All pods · $n ${n == 1 ? 'issue' : 'issues'}',
        actions: [_NewIssueButton(c)],
        query: const IssueQuery(excludeStatuses: {'Triage'}, groupBy: GroupBy.pod),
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
