// A main area that just names the target, for shell tests that are not about the pages.
import 'package:flutter/widgets.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/shell/nav.dart';

/// A placeholder main area: the target's title.
Widget placeholderMain(BuildContext context, NavTarget target) {
  final label = switch (target) {
    WorkspaceTarget() => 'Workspace',
    TriageTarget(:final team) => '$team · Triage',
    TeamIssuesTarget(:final team) => '$team · Issues',
    TeamProjectsTarget(:final team) => '$team · Projects',
    TeamDocumentsTarget(:final team) => '$team · Documents',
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
