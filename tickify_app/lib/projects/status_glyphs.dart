/// Which [StatusIcon] glyph stands for a project or milestone status.
library;

/// The glyph (a [StatusIcon] status) that stands for a project status: the defaults have their own, the older ones
/// (Planning, Active, Paused) map to the nearest, a pod's own get the accent ring.
String statusGlyphFor(String projectStatus) => switch (projectStatus) {
  'Backlog' || 'Planning' => 'Backlog',
  'Scoping' || 'Paused' => 'Todo',
  'In Progress' || 'Active' => 'In Progress',
  'Completed' => 'Done',
  'Live' => 'Live',
  'Canceled' => 'Canceled',
  _ => projectStatus,
};

/// The issue status whose glyph stands for a milestone status (`milestoneStatus`: Planned, In Progress, Done or
/// Canceled): Planned is the dashed ring of something not started, the rest are the issue glyphs of the same name.
String milestoneGlyphFor(String milestoneStatus) => switch (milestoneStatus) {
  'In Progress' => 'In Progress',
  'Done' => 'Done',
  'Canceled' => 'Canceled',
  _ => 'Backlog',
};
