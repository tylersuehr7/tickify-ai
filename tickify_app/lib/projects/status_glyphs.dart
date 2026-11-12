/// Which [StatusIcon] glyph stands for a project or milestone status.
library;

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

/// The issue status whose glyph stands for a milestone status.
String milestoneGlyphFor(String? milestoneStatus) => switch (milestoneStatus) {
  'Planned' => 'Backlog',
  final s? => s,
  null => 'Backlog',
};
