// A main area that just names the target, for shell tests that are not about the pages.
import 'package:flutter/widgets.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/shell/nav.dart';

/// A placeholder main area: the target's title.
Widget placeholderMain(BuildContext context, NavTarget target) {
  final label = switch (target) {
    WorkspaceTarget() => 'Workspace',
    TriageTarget(:final pod) => '$pod · Triage',
    PodIssuesTarget(:final pod) => '$pod · Issues',
    AllTriageTarget() => 'All pods · Triage',
    AllIssuesTarget() => 'All pods · Issues',
    PodProjectsTarget(:final pod) => '$pod · Projects',
    LibraryTarget(pod: final pod?) => '$pod · Library',
    LibraryTarget() => 'Library',
    AgentsTarget() => 'Agents',
    ProjectTarget(:final project) => project,
    MilestoneTarget(:final project, :final milestone) => '$project · $milestone',
    IssueTarget(:final issue) => issue,
    DocTarget(:final path) => path,
    ProblemsTarget() => 'Problems',
    SettingsTarget() => 'Settings',
    NeedsAttentionTarget() => 'Needs attention',
  };
  return Padding(
    padding: const EdgeInsets.all(ThemeTokens.s6),
    child: TText(label, kind: TextKind.title),
  );
}
