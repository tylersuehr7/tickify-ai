/// Rules about projects and milestones: their statuses and their progress.
library;

import 'package:tickify_core/tickify_core.dart';

/// A project's status; a project whose README names none is in Backlog.
String statusOf(Project p) => p.status ?? 'Backlog';

/// The glyph (a [StatusIcon] status) that stands for a project status: the defaults have their own, the older ones
/// (Planning, Active, Paused) map to the nearest, a team's own get the accent ring.
String statusGlyphFor(String projectStatus) => switch (projectStatus) {
  'Backlog' || 'Planning' => 'Backlog',
  'Scoping' || 'Paused' => 'Todo',
  'In Progress' || 'Active' => 'In Progress',
  'Completed' => 'Done',
  'Live' => 'Live',
  'Canceled' => 'Canceled',
  _ => projectStatus,
};

/// Whether a project is underway (Home lists these).
bool isUnderway(Project p) => const {'In Progress', 'Active'}.contains(statusOf(p));

/// Whether a project is finished, for dimming.
bool isFinished(Project p) => const {'Completed', 'Live', 'Canceled'}.contains(statusOf(p));

/// How far along a project is: issues done of those not canceled.
({int done, int total}) projectProgress(Workspace ws, Project p) {
  var done = 0, total = 0;
  for (final i in ws.issues.values) {
    if (i.projectId != p.id || i.status == 'Canceled') continue;
    total++;
    if (i.status == 'Done') done++;
  }
  return (done: done, total: total);
}

/// Progress for a milestone (UX-11): Done and In Review against the total. Statuses that resolve blockers without
/// being Done or In Review (Canceled) are left out of the total.
({int done, int inReview, int total, int left}) milestoneProgress(Workspace ws, Project p, String milestone) {
  final team = ws.team(p.teamKey);
  final closed = {...?team?.resolvesBlockers}..removeAll(const {'Done', 'In Review'});
  final issues = ws.index.workOrder(p, milestone: milestone);
  final counted = issues.where((i) => !closed.contains(i.status)).toList();
  return (
    done: counted.where((i) => i.status == 'Done').length,
    inReview: counted.where((i) => i.status == 'In Review').length,
    total: counted.length,
    left: issues.length - counted.length,
  );
}

/// The issue status whose glyph stands for a milestone status.
String milestoneGlyphFor(String? milestoneStatus) => switch (milestoneStatus) {
  'Planned' => 'Backlog',
  final s? => s,
  null => 'Backlog',
};
