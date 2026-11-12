/// A popover menu: a short list of choices hanging below a button.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'text.dart';

/// One line of a [PopoverMenu].
sealed class MenuEntry {
  const MenuEntry();
}

/// Something to choose.
final class MenuItem extends MenuEntry {
  /// Creates an item; [id] keys it (`ValueKey(id)`).
  const MenuItem(this.id, this.label, this.onTap, {this.leading, this.detail, this.shortcut});

  /// Its key.
  final String id;

  /// What it says.
  final String label;

  /// What choosing it does.
  final VoidCallback onTap;

  /// A small mark before the label.
  final Widget? leading;

  /// Faint text after the label (a path).
  final String? detail;

  /// Its keyboard shortcut, as a hint.
  final String? shortcut;
}

/// A small faint title over the items below it.
final class MenuLabel extends MenuEntry {
  /// Creates a label.
  const MenuLabel(this.text);

  /// What it says.
  final String text;
}

/// A thin line between groups of items.
final class MenuDivider extends MenuEntry {
  /// Creates a divider.
  const MenuDivider();
}

/// A menu below [anchor] (a rectangle in window coordinates). Arrow keys and Enter choose; Esc or a click outside
/// closes it.
class PopoverMenu extends StatefulWidget {
  /// Creates the menu; [id] keys its box (`ValueKey(id)`).
  const PopoverMenu({
    super.key,
    required this.id,
    required this.anchor,
    required this.entries,
    required this.onClose,
    this.header,
    this.width = 232,
  });

  /// Its box's key.
  final String id;

  /// What it hangs from.
  final Rect anchor;

  /// Its lines, in order.
  final List<MenuEntry> entries;

  /// Closes it.
  final VoidCallback onClose;

  /// Shown above the entries.
  final Widget? header;

  /// How wide it is.
  final double width;

  @override
  State<PopoverMenu> createState() => _PopoverMenuState();
}

class _PopoverMenuState extends State<PopoverMenu> {
  final _focus = FocusNode(debugLabel: 'popover-menu');
  var _selected = -1; // none until the mouse or an arrow key picks one

  List<MenuItem> get _items => widget.entries.whereType<MenuItem>().toList();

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

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final items = _items;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        widget.onClose();
      case LogicalKeyboardKey.arrowDown:
        setState(() => _selected = (_selected + 1) % items.length);
      case LogicalKeyboardKey.arrowUp:
        setState(() => _selected = _selected <= 0 ? items.length - 1 : _selected - 1);
      case LogicalKeyboardKey.enter when _selected >= 0:
        items[_selected].onTap();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final items = _items;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onClose),
        ),
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _BelowOrAbove(widget.anchor, widget.width),
            child: Focus(
              focusNode: _focus,
              onKeyEvent: _onKey,
              child: Container(
                key: ValueKey(widget.id),
                padding: const EdgeInsets.all(ThemeTokens.s2 + 2),
                decoration: BoxDecoration(
                  color: t.surface,
                  border: Border.all(color: t.border),
                  borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
                  boxShadow: ThemeTokens.popoverShadow,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ?widget.header,
                    for (final entry in widget.entries)
                      switch (entry) {
                        MenuItem() => _Row(
                          item: entry,
                          selected: items.indexOf(entry) == _selected,
                          onHover: () => setState(() => _selected = items.indexOf(entry)),
                        ),
                        MenuLabel(:final text) => Padding(
                          padding: const EdgeInsets.fromLTRB(
                            ThemeTokens.s3,
                            ThemeTokens.s2,
                            ThemeTokens.s3,
                            ThemeTokens.s2,
                          ),
                          child: Text(text, style: t.small.copyWith(color: t.textFaint)),
                        ),
                        MenuDivider() => Container(
                          height: 1,
                          margin: const EdgeInsets.symmetric(vertical: ThemeTokens.s2 - 2),
                          color: t.border,
                        ),
                      },
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Puts the menu below [anchor], or above it when there is no room below, and inside the window.
class _BelowOrAbove extends SingleChildLayoutDelegate {
  _BelowOrAbove(this.anchor, this.width);
  final Rect anchor;
  final double width;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(minWidth: width, maxWidth: width, maxHeight: constraints.maxHeight - 16);

  @override
  Offset getPositionForChild(Size size, Size child) {
    final left = anchor.left.clamp(8.0, size.width - child.width - 8);
    final below = anchor.bottom + 6;
    final top = below + child.height <= size.height - 8 ? below : anchor.top - 6 - child.height;
    return Offset(left, top.clamp(8.0, size.height - child.height - 8));
  }

  @override
  bool shouldRelayout(_BelowOrAbove old) => old.anchor != anchor || old.width != width;
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.selected, required this.onHover});
  final MenuItem item;
  final bool selected;
  final VoidCallback onHover;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(),
      child: GestureDetector(
        key: ValueKey(item.id),
        behavior: HitTestBehavior.opaque,
        onTap: item.onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: selected ? t.selected : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              if (item.leading != null) ...[item.leading!, const SizedBox(width: ThemeTokens.s3)],
              // The label (and its detail) take the width, so a shortcut always sits at the right edge.
              if (item.detail == null)
                Expanded(child: TText(item.label))
              else ...[
                Flexible(child: TText(item.label)),
                const SizedBox(width: ThemeTokens.s3),
                Expanded(
                  child: Text(
                    item.detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: t.textFaint),
                  ),
                ),
              ],
              if (item.shortcut != null) ...[const SizedBox(width: ThemeTokens.s3), TKbd(item.shortcut!)],
            ],
          ),
        ),
      ),
    );
  }
}
