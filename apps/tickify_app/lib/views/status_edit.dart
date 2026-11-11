import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import 'picker.dart';
import 'projects_page.dart';

/// The issue status whose glyph stands for a milestone status.
String milestoneGlyphFor(String? milestoneStatus) => switch (milestoneStatus) {
  'Planned' => 'Backlog',
  final s? => s,
  null => 'Backlog',
};

/// The status picker for [p]: choosing one writes it to the project's README.
PickerSpec projectStatusSpec(WorkspaceController c, Project p) => PickerSpec(
  title: 'Status · ${p.id}',
  items: () {
    final now = c.workspace?.project(p.id);
    return [
      for (final s in c.workspace?.team(p.teamKey)?.projectStatuses ?? const <String>[])
        PickerItem(s, s, leading: StatusIcon(statusGlyphFor(s)), checked: now != null && statusOf(now) == s),
    ];
  },
  choose: (it) => c.apply(SetProjectProperty(p.id, 'status', it.id)),
);

/// The status picker for milestone [m] of [p].
PickerSpec milestoneStatusSpec(WorkspaceController c, Project p, Milestone m) => PickerSpec(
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

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// A picker that takes a `YYYY-MM-DD` date typed in (or clears it): [apply] gets the date, or null to clear.
PickerSpec dateSpec({required String title, required String? current, required void Function(String? date) apply}) =>
    PickerSpec(
      title: title,
      placeholder: current ?? 'YYYY-MM-DD',
      items: () => [if (current != null) const PickerItem('clear', 'Clear the date')],
      choose: (_) => apply(null),
      freeText: (text) {
        if (!_isoDate.hasMatch(text)) return 'Use YYYY-MM-DD, like 2027-03-31';
        apply(text);
        return null;
      },
    );

/// A picker that takes a new name typed in.
PickerSpec nameSpec({required String title, required String current, required void Function(String name) apply}) =>
    PickerSpec(
      title: title,
      placeholder: current,
      items: () => const [],
      freeText: (text) {
        apply(text);
        return null;
      },
    );

/// A small button-like value in a page header: [label] with a chevron, hover-highlighted. Opens a picker.
class ValueButton extends StatefulWidget {
  /// Creates the button.
  const ValueButton({super.key, required this.label, required this.onTap, this.leading, this.faint = false});

  /// The current value (or a prompt to set one).
  final String label;

  /// Opens the picker; null makes it plain text.
  final VoidCallback? onTap;

  /// A glyph before the label.
  final Widget? leading;

  /// Dim: nothing is set yet.
  final bool faint;

  @override
  State<ValueButton> createState() => _ValueButtonState();
}

class _ValueButtonState extends State<ValueButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: enabled && _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) ...[widget.leading!, const SizedBox(width: TickityThemeTokens.s3)],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(color: widget.faint ? t.textFaint : t.textDim),
                ),
              ),
              if (enabled && _hover) ...[
                const SizedBox(width: TickityThemeTokens.s2),
                TChevronDown(color: t.textFaint),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
