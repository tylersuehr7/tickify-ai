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

  /// A team (made from the sidebar footer and the palette: it belongs to no team).
  team('New team', null);

  const NewKind(this.label, this.shortcut);

  /// The menu text.
  final String label;

  /// Its keyboard shortcut, shown as a hint, if it has one.
  final String? shortcut;
}

/// The menu on a team's "+": what you can make in that team, with its shortcut.
class NewMenu extends StatelessWidget {
  /// Creates the menu below [anchor].
  const NewMenu({super.key, required this.anchor, required this.onPick, required this.onClose, this.teamName});

  /// The button's rectangle, in window coordinates.
  final Rect anchor;

  /// An item was chosen.
  final ValueChanged<NewKind> onPick;

  /// Closes it.
  final VoidCallback onClose;

  /// The team it is scoped to: this menu is for making things in a team, so it has no "New team".
  final String? teamName;

  /// What a team's "+" offers.
  static const _kinds = [NewKind.issue, NewKind.project, NewKind.document];

  @override
  Widget build(BuildContext context) => PopoverMenu(
    id: 'new-menu',
    anchor: anchor,
    onClose: onClose,
    entries: [
      if (teamName != null) MenuLabel('In $teamName'),
      for (final kind in _kinds) MenuItem('new-${kind.name}', kind.label, () => onPick(kind), shortcut: kind.shortcut),
    ],
  );
}
