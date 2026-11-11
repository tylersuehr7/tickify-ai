import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';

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

/// The menu on a team's "+": what you can make in that team, with its shortcut, as a popover beside the "+". Arrow
/// keys and Enter work; Esc or a click outside closes it.
class NewMenu extends StatefulWidget {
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

  @override
  State<NewMenu> createState() => _NewMenuState();
}

class _NewMenuState extends State<NewMenu> {
  /// What a team's "+" offers.
  static const _kinds = [NewKind.issue, NewKind.project, NewKind.document];

  var _sel = 0;
  final _focus = FocusNode(debugLabel: 'new-menu');

  @override
  void initState() {
    super.initState();
    // Autofocus would lose to the shell, which holds focus; take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _move(int delta) => setState(() => _sel = (_sel + delta) % _kinds.length);

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      widget.onClose();
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (k == LogicalKeyboardKey.enter) {
      widget.onPick(_kinds[_sel]);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    const width = 232.0;
    final left = widget.anchor.left.clamp(8.0, size.width - width - 8);
    final top = widget.anchor.bottom + 6;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onClose),
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _onKey,
            child: Container(
              key: const ValueKey('new-menu'),
              padding: const EdgeInsets.all(TickityThemeTokens.s2 + 2),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                boxShadow: TickityThemeTokens.popoverShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.teamName != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TickityThemeTokens.s3,
                        TickityThemeTokens.s2,
                        TickityThemeTokens.s3,
                        TickityThemeTokens.s3,
                      ),
                      child: Text('In ${widget.teamName}', style: t.small.copyWith(color: t.textFaint)),
                    ),
                  for (final (k, kind) in _kinds.indexed)
                    _Item(
                      kind: kind,
                      selected: _sel == k,
                      onTap: () => widget.onPick(kind),
                      onHover: () => setState(() => _sel = k),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.kind, required this.selected, required this.onTap, required this.onHover});
  final NewKind kind;
  final bool selected;
  final VoidCallback onTap, onHover;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(),
      child: GestureDetector(
        key: ValueKey('new-${kind.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: selected ? t.selected : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              Expanded(child: TText(kind.label)),
              if (kind.shortcut != null) TKbd(kind.shortcut!),
            ],
          ),
        ),
      ),
    );
  }
}
