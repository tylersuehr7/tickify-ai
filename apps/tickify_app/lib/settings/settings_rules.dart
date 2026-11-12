/// Rules about a team's workflow lists, as Settings edits them.
library;

import 'package:tickify_core/tickify_core.dart';

/// Where a new status goes: before the closing ones (Done, Canceled; Completed, Live), so it is part of the open
/// workflow.
int insertStatusAt(List<String> statuses) {
  final k = statuses.indexWhere((s) => const {'Done', 'Canceled', 'Completed', 'Live'}.contains(s));
  return k < 0 ? statuses.length : k;
}

/// Whose statuses a list holds: a team has one for its issues, its projects and its milestones.
enum StatusKind {
  /// Its issues' statuses (`statuses`).
  issue('statuses', 'issue', 'status', ''),

  /// Its projects' statuses (`project_statuses`).
  project('project_statuses', 'project', 'pstatus', 'p-'),

  /// Its milestones' statuses (`milestone_statuses`).
  milestone('milestone_statuses', 'milestone', 'mstatus', 'm-');

  const StatusKind(this.key, this.noun, this.rowPrefix, this.actionPrefix);

  /// The team README key.
  final String key;

  /// What has them: issue, project, milestone.
  final String noun;

  /// Row keys: `status-Todo`, `pstatus-Live`, `mstatus-Planned`.
  final String rowPrefix;

  /// Action keys: `up-Todo`, `up-p-Live`, `up-m-Planned`.
  final String actionPrefix;
}

/// [team]'s statuses of [kind], in workflow order.
List<String> statusesOf(Team team, StatusKind kind) => switch (kind) {
  StatusKind.issue => team.statuses,
  StatusKind.project => team.projectStatuses,
  StatusKind.milestone => team.milestoneStatuses,
};

/// How many of [team]'s issues, projects or milestones are in each status of [kind]. A status nothing is in is absent.
Map<String, int> statusUseCounts(Workspace ws, Team team, StatusKind kind) {
  final projects = ws.projects.values.where((p) => p.teamKey == team.key);
  final used = switch (kind) {
    StatusKind.issue => [for (final i in ws.issues.values.where((i) => i.teamKey == team.key)) i.status],
    StatusKind.project => [for (final p in projects) p.status ?? 'Backlog'],
    StatusKind.milestone => [
      for (final p in projects)
        for (final m in p.milestones.values) ?m.status,
    ],
  };
  final counts = <String, int>{};
  for (final s in used) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  return counts;
}

/// How many of [team]'s issues (or, [forProjects], projects) carry [label].
int labelUseCount(Workspace ws, Team team, String label, {required bool forProjects}) => forProjects
    ? ws.projects.values.where((p) => p.teamKey == team.key && p.labels.contains(label)).length
    : ws.issues.values.where((i) => i.teamKey == team.key && i.labels.contains(label)).length;

/// [list] with [item] moved up ([delta] -1) or down (+1), or unchanged at either end.
List<String> moveItem(List<String> list, String item, int delta) {
  final from = list.indexOf(item), to = from + delta;
  if (from < 0 || to < 0 || to >= list.length) return list;
  return [...list]
    ..removeAt(from)
    ..insert(to, item);
}
