/// Pickers for a project's or a milestone's status.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import 'status_glyphs.dart';

/// The status picker for [p]: choosing one writes it to the project's README.
PickerSpec projectStatusSpec(WorkspaceRepository c, Project p) => PickerSpec(
  title: 'Status · ${p.id}',
  items: () {
    final now = c.workspace?.project(p.id);
    return [
      for (final s in c.workspace?.team(p.teamKey)?.projectStatuses ?? const <String>[])
        PickerItem(s, s, leading: StatusIcon(statusGlyphFor(s)), checked: now != null && projectStatus(now) == s),
    ];
  },
  choose: (it) => c.apply(SetProjectProperty(p.id, 'status', it.id)),
);

/// The status picker for milestone [m] of [p].
PickerSpec milestoneStatusSpec(WorkspaceRepository c, Project p, Milestone m) => PickerSpec(
  title: 'Status · ${m.title}',
  items: () {
    final now = c.workspace?.project(p.id)?.milestones[m.id];
    return [
      for (final s in c.workspace?.team(p.teamKey)?.milestoneStatuses ?? defaultMilestoneStatuses)
        PickerItem(s, s, leading: StatusIcon(milestoneGlyphFor(s)), checked: now?.status == s),
    ];
  },
  choose: (it) => c.apply(SetMilestoneProperty(p.id, m.id, 'status', it.id)),
);
