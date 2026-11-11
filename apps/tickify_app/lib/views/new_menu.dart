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

  /// A team.
  team('New team', null);

  const NewKind(this.label, this.shortcut);

  /// The menu text.
  final String label;

  /// Its keyboard shortcut, shown as a hint, if it has one.
  final String? shortcut;
}

/// The New menu: every thing you can make, with its shortcut, as a popover under the button that opened it. Arrow
/// keys and Enter work; Esc or a click outside closes it. [team] scopes it ("in Orbit") when opened from a team.
class NewMenu extends StatefulWidget {
  /// Creates the menu below [anchor].
  const NewMenu({
    super.key,
    required this.anchor,
    required this.onPick,
    required this.onClose,
    this.teamName,
    this.hasTeams = true,
  });

  /// The button's rectangle, in window coordinates.
  final Rect anchor;

  /// An item was chosen.
  final ValueChanged<NewKind> onPick;

  /// Closes it.
  final VoidCallback onClose;

  /// The team it is scoped to.
  final String? teamName;

  /// Whether a team exists (without one only New team makes sense).
  final bool hasTeams;

  @override
  State<NewMenu> createState() => _NewMenuState();
}

class _NewMenuState extends State<NewMenu> {
  late var _sel = widget.hasTeams ? 0 : NewKind.team.index;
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

  bool _enabled(NewKind k) => widget.hasTeams || k == NewKind.team;

  void _move(int delta) {
    var k = _sel;
    do {
      k = (k + delta) % NewKind.values.length;
      if (k < 0) k += NewKind.values.length;
    } while (!_enabled(NewKind.values[k]));
    setState(() => _sel = k);
  }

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
      widget.onPick(NewKind.values[_sel]);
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
                  for (final kind in NewKind.values) ...[
                    if (kind == NewKind.team)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
                        child: const TDivider(),
                      ),
                    _Item(
                      kind: kind,
                      selected: _sel == kind.index,
                      enabled: _enabled(kind),
                      onTap: () => widget.onPick(kind),
                      onHover: () => setState(() => _sel = kind.index),
                    ),
                  ],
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
  const _Item({
    required this.kind,
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.onHover,
  });
  final NewKind kind;
  final bool selected, enabled;
  final VoidCallback onTap, onHover;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => enabled ? onHover() : null,
      child: GestureDetector(
        key: ValueKey('new-${kind.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: selected && enabled ? t.selected : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              Expanded(child: TText(kind.label, color: enabled ? null : t.textFaint)),
              if (kind.shortcut != null) TKbd(kind.shortcut!),
            ],
          ),
        ),
      ),
    );
  }
}
