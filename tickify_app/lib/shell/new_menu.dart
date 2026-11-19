import 'package:flutter/widgets.dart';

import '../common/widgets.dart';

/// What the New menu makes.
enum NewKind {
  /// An issue (opens the create dialog).
  issue('New issue', 'C'),

  /// A project.
  project('New project', null),

  /// A document.
  document('New document', null),

  /// A milestone (made from a project's page, the palette or its Milestones tab).
  milestone('New milestone', null),

  /// A pod (made from the sidebar footer and the palette: it belongs to no pod).
  pod('New pod', null);

  const NewKind(this.label, this.shortcut);

  /// The menu text.
  final String label;

  /// Its keyboard shortcut, shown as a hint, if it has one.
  final String? shortcut;
}

/// The menu on a pod's "+": what you can make in that pod, with its shortcut.
class NewMenu extends StatelessWidget {
  /// Creates the menu below [anchor].
  const NewMenu({super.key, required this.anchor, required this.onPick, required this.onClose, this.podName});

  /// The button's rectangle, in window coordinates.
  final Rect anchor;

  /// An item was chosen.
  final ValueChanged<NewKind> onPick;

  /// Closes it.
  final VoidCallback onClose;

  /// The pod it is scoped to: this menu is for making things in a pod, so it has no "New pod".
  final String? podName;

  /// What a pod's "+" offers.
  static const _kinds = [NewKind.issue, NewKind.project, NewKind.document];

  @override
  Widget build(BuildContext context) => PopoverMenu(
    id: 'new-menu',
    anchor: anchor,
    onClose: onClose,
    entries: [
      if (podName != null) MenuLabel('In $podName'),
      for (final kind in _kinds) MenuItem('new-${kind.name}', kind.label, () => onPick(kind), shortcut: kind.shortcut),
    ],
  );
}
