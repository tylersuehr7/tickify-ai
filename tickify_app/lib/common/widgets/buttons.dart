/// Buttons, chips and the segmented control.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'dropdown.dart';

/// A small rounded label.
class TChip extends StatelessWidget {
  /// Creates a chip.
  const TChip(this.label, {super.key, this.color});

  /// The text.
  final String label;

  /// A dot color, if any.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: 2),
      decoration: BoxDecoration(
        color: (color ?? t.textDim).withValues(alpha: color == null ? .12 : .14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (color != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: ThemeTokens.s2),
          ],
          Text(
            label,
            style: t.small.copyWith(color: color ?? t.textDim, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// Button styles.
enum ButtonKind {
  /// Filled accent.
  primary,

  /// Outlined.
  secondary,

  /// Text only.
  ghost,
}

/// A compact button with an optional keyboard hint.
class TButton extends StatefulWidget {
  /// Creates a button.
  const TButton(this.label, {super.key, this.onPressed, this.kind = ButtonKind.secondary, this.shortcut});

  /// The label.
  final String label;

  /// Tap handler; null disables.
  final VoidCallback? onPressed;

  /// The style.
  final ButtonKind kind;

  /// A shortcut hint shown after the label, e.g. `⌘K`.
  final String? shortcut;

  @override
  State<TButton> createState() => _TButtonState();
}

class _TButtonState extends State<TButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onPressed != null;
    final (bg, fg, border) = switch (widget.kind) {
      ButtonKind.primary => (
        _hover && enabled ? Color.lerp(t.accent, const Color(0xFFFFFFFF), .12)! : t.accent,
        const Color(0xFFFFFFFF),
        const Color(0x00000000),
      ),
      ButtonKind.secondary => (_hover && enabled ? Color.alphaBlend(t.hover, t.raised) : t.raised, t.text, t.border),
      ButtonKind.ghost => (_hover && enabled ? t.hover : const Color(0x00000000), t.textDim, const Color(0x00000000)),
    };
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
              boxShadow: widget.kind == ButtonKind.primary
                  ? [BoxShadow(color: t.accent.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 2))]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.label,
                  style: t.body.copyWith(color: fg, fontWeight: FontWeight.w500),
                ),
                if (widget.shortcut != null) ...[
                  const SizedBox(width: ThemeTokens.s3),
                  Text(
                    widget.shortcut!,
                    style: t.small.copyWith(color: widget.kind == ButtonKind.primary ? fg : t.textFaint),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A filter that is on or off, as a pill: on, it is tinted with the accent and shows a dot.
class TFilterChip extends StatefulWidget {
  /// Creates the chip.
  const TFilterChip({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.trailing,
    this.chevron = false,
  });

  /// The text.
  final String label;

  /// Whether the filter applies.
  final bool active;

  /// Toggles it.
  final VoidCallback onTap;

  /// Text after the label.
  final String? trailing;

  /// A down chevron after the label: the chip opens a chooser.
  final bool chevron;

  @override
  State<TFilterChip> createState() => _TFilterChipState();
}

class _TFilterChipState extends State<TFilterChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = widget.active;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3 + 2),
          decoration: BoxDecoration(
            color: on ? t.accent.withValues(alpha: .14) : (_hover ? t.hover : const Color(0x00000000)),
            border: Border.all(color: on ? t.accent.withValues(alpha: .45) : t.border),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (on) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: ThemeTokens.s2 + 1),
              ],
              Text(
                widget.label,
                style: t.small.copyWith(fontSize: 12, color: on ? t.accent : t.textDim, fontWeight: FontWeight.w500),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: ThemeTokens.s2),
                Text(widget.trailing!, style: t.small.copyWith(color: t.textFaint)),
              ],
              if (widget.chevron) ...[
                const SizedBox(width: ThemeTokens.s2),
                TChevronDown(color: on ? t.accent : t.textFaint),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A segmented control: one pill with the selected option raised and tinted with the accent.
class TSegmented extends StatelessWidget {
  /// Creates the control.
  const TSegmented({super.key, required this.options, required this.selected, required this.onSelect});

  /// The labels.
  final List<String> options;

  /// The selected index.
  final int selected;

  /// An option was chosen.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: t.hover, borderRadius: BorderRadius.circular(ThemeTokens.radius)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (k, o) in options.indexed)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: ValueKey('segment-$o'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(k),
                child: AnimatedContainer(
                  duration: ThemeTokens.quick,
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: k == selected
                        ? Color.alphaBlend(t.accent.withValues(alpha: .16), t.raised)
                        : const Color(0x00000000),
                    border: Border.all(color: k == selected ? t.accent.withValues(alpha: .4) : const Color(0x00000000)),
                    borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
                    boxShadow: k == selected ? const [BoxShadow(color: Color(0x22000000), blurRadius: 3)] : null,
                  ),
                  child: Text(
                    o,
                    style: t.small.copyWith(
                      color: k == selected ? t.accent : t.textDim,
                      fontWeight: FontWeight.w500,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
