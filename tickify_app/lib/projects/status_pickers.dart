/// The picker for a project's status (a milestone's is not set: it follows from its issues).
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
      for (final s in c.workspace?.pod(p.podKey)?.projectStatuses ?? const <String>[])
        PickerItem(s, s, leading: StatusIcon(statusGlyphFor(s)), checked: now != null && projectStatus(now) == s),
    ];
  },
  choose: (it) => c.apply(SetProjectProperty(p.id, 'status', it.id)),
);
