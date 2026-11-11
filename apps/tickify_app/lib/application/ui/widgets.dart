import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'theme.dart';

/// Text in one of the token styles.
class TText extends StatelessWidget {
  /// Creates text.
  const TText(this.text, {super.key, this.kind = TextKind.body, this.color, this.maxLines = 1});

  /// The text.
  final String text;

  /// Which style.
  final TextKind kind;

  /// Override color.
  final Color? color;

  /// Lines before ellipsis.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = switch (kind) {
      TextKind.body => t.body,
      TextKind.dim => t.dim,
      TextKind.small => t.small,
      TextKind.heading => t.heading,
      TextKind.title => t.title,
      TextKind.mono => t.mono,
    };
    return Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: color == null ? style : style.copyWith(color: color),
    );
  }
}

/// Token text styles.
enum TextKind {
  /// Body.
  body,

  /// Secondary.
  dim,

  /// Small.
  small,

  /// Section heading.
  heading,

  /// Page title.
  title,

  /// Monospace (IDs).
  mono,
}

/// A status glyph: a disc with opposing arrows (Triage), dashed ring (Backlog), ring (Todo), half (In Progress), three-quarters (In Review), filled with a
/// check (Done), ring with a cross (Canceled); a team's own statuses get an accent ring with a dot.
class StatusIcon extends StatelessWidget {
  /// Creates the icon.
  const StatusIcon(this.status, {super.key, this.size = 14});

  /// The status name.
  final String status;

  /// Diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = switch (status) {
      'Triage' => Color.lerp(t.warning, t.danger, .45)!,
      'Backlog' => t.textFaint,
      'Todo' => t.textDim,
      'In Progress' => t.warning,
      'In Review' => t.info,
      'Done' || 'Live' => t.success,
      'Canceled' => t.textFaint,
      _ => t.accent, // a team's own status (Settings adds them): a ring with a dot
    };
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _StatusPainter(status, color, t.bg)),
    );
  }
}

class _StatusPainter extends CustomPainter {
  _StatusPainter(this.status, this.color, this.bg);
  final String status;
  final Color color, bg;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 1;
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final fill = Paint()..color = color;
    switch (status) {
      case 'Triage':
        // Linear's triage mark: a filled disc with two opposing arrows.
        canvas.drawCircle(c, r + .5, fill);
        final arrow = Paint()
          ..color = bg
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * .09
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final w = size.width, head = w * .13;
        final top = w * .38, bottom = w * .62, left = w * .28, right = w * .72;
        canvas.drawLine(Offset(left, top), Offset(right, top), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(right - head, top - head)
            ..lineTo(right, top)
            ..lineTo(right - head, top + head),
          arrow,
        );
        canvas.drawLine(Offset(right, bottom), Offset(left, bottom), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(left + head, bottom - head)
            ..lineTo(left, bottom)
            ..lineTo(left + head, bottom + head),
          arrow,
        );
      case 'Backlog':
        for (var k = 0; k < 8; k++) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: r), k * math.pi / 4, math.pi / 8, false, ring);
        }
      case 'In Progress' || 'In Review':
        canvas.drawCircle(c, r, ring);
        final sweep = status == 'In Progress' ? math.pi : 1.5 * math.pi;
        canvas.drawArc(Rect.fromCircle(center: c, radius: r - 2.5), -math.pi / 2, sweep, true, fill);
      case 'Live':
        // Shipped and running: a ring around a dot.
        canvas.drawCircle(c, r, ring);
        canvas.drawCircle(c, r * .45, fill);
      case 'Done':
        canvas.drawCircle(c, r, fill);
        final check = Paint()
          ..color = bg
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        final path = Path()
          ..moveTo(c.dx - r * 0.45, c.dy)
          ..lineTo(c.dx - r * 0.1, c.dy + r * 0.35)
          ..lineTo(c.dx + r * 0.45, c.dy - r * 0.35);
        canvas.drawPath(path, check);
      case 'Canceled':
        canvas.drawCircle(c, r, ring);
        canvas.drawLine(c.translate(-r * 0.45, -r * 0.45), c.translate(r * 0.45, r * 0.45), ring);
        canvas.drawLine(c.translate(r * 0.45, -r * 0.45), c.translate(-r * 0.45, r * 0.45), ring);
      case 'Todo':
        canvas.drawCircle(c, r, ring);
      default:
        canvas.drawCircle(c, r, ring);
        canvas.drawCircle(c, 1.5, fill);
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) => old.status != status || old.color != color || old.bg != bg;
}

/// A priority glyph: three bars filled by level (High 3, Medium 2, Low 1), a filled square with `!` for Urgent, a
/// dash for None.
class PriorityIcon extends StatelessWidget {
  /// Creates the icon.
  const PriorityIcon(this.priority, {super.key, this.size = 14});

  /// 0–4.
  final int priority;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _PriorityPainter(priority, t)),
    );
  }
}

class _PriorityPainter extends CustomPainter {
  _PriorityPainter(this.priority, this.t);
  final int priority;
  final TickityThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (priority == 1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
        Paint()..color = t.danger,
      );
      final p = Paint()..color = t.bg;
      canvas.drawRect(Rect.fromLTWH(w / 2 - 1, w * 0.2, 2, w * 0.4), p);
      canvas.drawRect(Rect.fromLTWH(w / 2 - 1, w * 0.7, 2, 2), p);
      return;
    }
    if (priority <= 0 || priority > 4) {
      canvas.drawRect(Rect.fromLTWH(w * 0.2, w / 2 - 0.75, w * 0.6, 1.5), Paint()..color = t.textFaint);
      return;
    }
    final filled = 5 - priority; // High 3, Medium 2, Low 1
    for (var k = 0; k < 3; k++) {
      final h = w * (0.35 + 0.25 * k);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * (0.1 + 0.3 * k), w - h, w * 0.22, h), const Radius.circular(1)),
        Paint()..color = k < filled ? t.textDim : t.border,
      );
    }
  }

  @override
  bool shouldRepaint(_PriorityPainter old) => old.priority != priority || old.t != t;
}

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
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3, vertical: 2),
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
            const SizedBox(width: TickityThemeTokens.s2),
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
            duration: TickityThemeTokens.quick,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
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
                  const SizedBox(width: TickityThemeTokens.s3),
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

/// An `EditableText` with mouse and touch editing: a click places the caret and takes focus, drag and double-click
/// select. (A bare `EditableText` has no gestures; this is what `TextField` builds on, without Material.)
class TEditable extends StatefulWidget {
  /// Creates the field.
  const TEditable({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.style,
    this.maxLines = 1,
    this.minLines,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  /// The text.
  final TextEditingController controller;

  /// Focus.
  final FocusNode focusNode;

  /// Text style.
  final TextStyle style;

  /// Lines before it scrolls; null grows without limit (a document).
  final int? maxLines;

  /// Lines it always shows.
  final int? minLines;

  /// Focus on mount.
  final bool autofocus;

  /// Text changed.
  final ValueChanged<String>? onChanged;

  /// Enter pressed (single-line fields only).
  final ValueChanged<String>? onSubmitted;

  @override
  State<TEditable> createState() => _TEditableState();
}

class _TEditableState extends State<TEditable> implements TextSelectionGestureDetectorBuilderDelegate {
  @override
  final editableTextKey = GlobalKey<EditableTextState>();
  @override
  bool get forcePressEnabled => false;
  @override
  bool get selectionEnabled => true;

  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return _gestures.buildGestureDetector(
      behavior: HitTestBehavior.translucent,
      child: EditableText(
        key: editableTextKey,
        controller: widget.controller,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        style: widget.style,
        cursorColor: t.accent,
        backgroundCursorColor: t.textFaint,
        selectionColor: t.accent.withValues(alpha: .28),
        maxLines: widget.maxLines,
        minLines: widget.minLines,
        keyboardType: widget.maxLines == 1 ? TextInputType.text : TextInputType.multiline,
        textInputAction: widget.maxLines == 1 ? TextInputAction.done : TextInputAction.newline,
        rendererIgnoresPointer: true,
        onSubmitted: widget.onSubmitted,
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// A single-line text input, with a placeholder and a focus ring.
class TInput extends StatefulWidget {
  /// Creates an input.
  const TInput({
    super.key,
    this.controller,
    this.placeholder = '',
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.focusNode,
    this.error = false,
  });

  /// The field's focus node (one is made if null).
  final FocusNode? focusNode;

  /// The text.
  final TextEditingController? controller;

  /// Shown when empty.
  final String placeholder;

  /// Focus on mount.
  final bool autofocus;

  /// Enter pressed.
  final ValueChanged<String>? onSubmitted;

  /// Text changed.
  final ValueChanged<String>? onChanged;

  /// Outline the field as invalid.
  final bool error;

  @override
  State<TInput> createState() => _TInputState();
}

class _TInputState extends State<TInput> {
  late final _controller = widget.controller ?? TextEditingController();
  late final _focus = widget.focusNode ?? FocusNode();

  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
    _controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    _controller.removeListener(_rebuild);
    if (widget.focusNode == null) _focus.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ring = widget.error ? t.danger : t.accent;
    return AnimatedContainer(
      duration: TickityThemeTokens.quick,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4 - 1),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: _focus.hasFocus || widget.error ? ring : t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
        boxShadow: _focus.hasFocus ? [BoxShadow(color: ring.withValues(alpha: .22), spreadRadius: 3)] : null,
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_controller.text.isEmpty)
            IgnorePointer(
              child: Text(widget.placeholder, style: t.body.copyWith(color: t.textFaint)),
            ),
          TEditable(
            controller: _controller,
            focusNode: _focus,
            autofocus: widget.autofocus,
            style: t.body,
            onSubmitted: widget.onSubmitted,
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}

/// A bordered surface.
class TPanel extends StatelessWidget {
  /// Creates a panel.
  const TPanel({super.key, required this.child, this.padding = const EdgeInsets.all(TickityThemeTokens.s4)});

  /// Contents.
  final Widget child;

  /// Inner padding.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg + 2),
      ),
      child: child,
    );
  }
}

/// A hairline.
class TDivider extends StatelessWidget {
  /// Creates a divider; [vertical] for a vertical line.
  const TDivider({super.key, this.vertical = false});

  /// Orientation.
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final c = TickifyTheme.of(context).border;
    return vertical ? Container(width: 1, color: c) : Container(height: 1, color: c);
  }
}

/// A keycap: a keyboard shortcut shown as a small rounded key (`⌘K`, `C`).
class TKbd extends StatelessWidget {
  /// Creates a keycap.
  const TKbd(this.label, {super.key});

  /// The key(s).
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    // No `alignment` here: an aligned Container grows to fill its parent, and a keycap in a fixed-height row (the
    // search pill) would become as tall as the row.
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: t.hover,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: t.small.copyWith(fontSize: 10.5, height: 1.3, color: t.textDim, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// One tab of a [TTabBar].
class TTab {
  /// Creates a tab.
  const TTab(this.label, {this.count});

  /// The text.
  final String label;

  /// A count shown after the text.
  final int? count;
}

/// Tabs as pills: the selected one raised (a soft fill and hairline), counts in small badges, hover tinted.
class TPillTabs extends StatelessWidget {
  /// Creates the tabs.
  const TPillTabs({super.key, required this.tabs, required this.selected, required this.onSelect});

  /// The tabs.
  final List<TTab> tabs;

  /// The selected index.
  final int selected;

  /// A tab was chosen.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (k, tab) in tabs.indexed) ...[
          if (k > 0) const SizedBox(width: TickityThemeTokens.s1),
          _PillTab(key: ValueKey('tab-${tab.label}'), tab: tab, selected: k == selected, onTap: () => onSelect(k)),
        ],
      ],
    );
  }
}

class _PillTab extends StatefulWidget {
  const _PillTab({super.key, required this.tab, required this.selected, required this.onTap});
  final TTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PillTab> createState() => _PillTabState();
}

class _PillTabState extends State<_PillTab> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: on ? Color.alphaBlend(t.hover, t.raised) : (_hover ? t.hover : const Color(0x00000000)),
            border: Border.all(color: on ? t.border : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
            boxShadow: on ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 2, offset: Offset(0, 1))] : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.tab.label,
                style: t.body.copyWith(
                  color: on ? t.text : t.textDim,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (widget.tab.count != null) ...[
                const SizedBox(width: TickityThemeTokens.s2 + 2),
                Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: on ? t.accent.withValues(alpha: .16) : t.hover,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${widget.tab.count}',
                    textAlign: TextAlign.center,
                    style: t.small.copyWith(
                      fontSize: 10.5,
                      color: on ? t.accent : t.textFaint,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Page tabs: [TPillTabs] on a band with a hairline under it, [trailing] (the tab's main action) at the right.
class TTabBar extends StatelessWidget {
  /// Creates the tab bar.
  const TTabBar({super.key, required this.tabs, required this.selected, required this.onSelect, this.trailing});

  /// The tabs.
  final List<TTab> tabs;

  /// The selected index.
  final int selected;

  /// A tab was chosen.
  final ValueChanged<int> onSelect;

  /// Actions at the right.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.fromLTRB(
        TickityThemeTokens.s6 - 4,
        TickityThemeTokens.s2,
        TickityThemeTokens.s6,
        TickityThemeTokens.s3,
      ),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            TPillTabs(tabs: tabs, selected: selected, onSelect: onSelect),
            const Spacer(),
            ?trailing,
          ],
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
          duration: TickityThemeTokens.quick,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3 + 2),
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
                const SizedBox(width: TickityThemeTokens.s2 + 1),
              ],
              Text(
                widget.label,
                style: t.small.copyWith(fontSize: 12, color: on ? t.accent : t.textDim, fontWeight: FontWeight.w500),
              ),
              if (widget.trailing != null) ...[
                const SizedBox(width: TickityThemeTokens.s2),
                Text(widget.trailing!, style: t.small.copyWith(color: t.textFaint)),
              ],
              if (widget.chevron) ...[
                const SizedBox(width: TickityThemeTokens.s2),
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
      decoration: BoxDecoration(color: t.hover, borderRadius: BorderRadius.circular(TickityThemeTokens.radius)),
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
                  duration: TickityThemeTokens.quick,
                  height: 22,
                  padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: k == selected
                        ? Color.alphaBlend(t.accent.withValues(alpha: .16), t.raised)
                        : const Color(0x00000000),
                    border: Border.all(color: k == selected ? t.accent.withValues(alpha: .4) : const Color(0x00000000)),
                    borderRadius: BorderRadius.circular(TickityThemeTokens.radius - 2),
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

/// A friendly nothing-here-yet: a big title, a line of help and an action.
class TEmptyState extends StatelessWidget {
  /// Creates the empty state.
  const TEmptyState({super.key, required this.title, required this.message, this.action, this.glyph});

  /// What is empty.
  final String title;

  /// What to do about it.
  final String message;

  /// The call to action.
  final Widget? action;

  /// A drawn glyph above the title.
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (glyph != null) ...[glyph!, const SizedBox(height: TickityThemeTokens.s5)],
            Text(title, style: t.heading.copyWith(fontSize: 16), textAlign: TextAlign.center),
            const SizedBox(height: TickityThemeTokens.s3),
            Text(message, style: t.dim, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: TickityThemeTokens.s5), action!],
          ],
        ),
      ),
    );
  }
}

/// A thin progress bar.
class TProgress extends StatelessWidget {
  /// Creates the bar; [value] is 0–1.
  const TProgress(this.value, {super.key, this.width = 72});

  /// Fraction done.
  final double value;

  /// Bar width.
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: width,
      height: 4,
      decoration: BoxDecoration(color: t.border, borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0, 1).toDouble(),
        child: DecoratedBox(
          decoration: BoxDecoration(color: t.success, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }
}

/// A pill that opens a menu below it: the options, the current one checked. A click outside or Esc closes it.
class TDropdown<T> extends StatefulWidget {
  /// Creates the dropdown.
  const TDropdown({super.key, required this.label, required this.options, required this.value, required this.onSelect});

  /// What it chooses ("Group").
  final String label;

  /// The options and their names.
  final List<(T, String)> options;

  /// The current option.
  final T value;

  /// An option was chosen.
  final ValueChanged<T> onSelect;

  @override
  State<TDropdown<T>> createState() => _TDropdownState<T>();
}

class _TDropdownState<T> extends State<TDropdown<T>> {
  final _menu = OverlayPortalController();
  final _link = LayerLink();
  final _focus = FocusNode(debugLabel: 'dropdown');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_menu.isShowing) {
      _menu.hide();
    } else {
      _menu.show();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    setState(() {});
  }

  void _close() {
    _menu.hide();
    _focus.unfocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final current = widget.options.where((o) => o.$1 == widget.value).firstOrNull?.$2 ?? '${widget.value}';
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _menu,
        overlayChildBuilder: (context) => Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close),
            ),
            CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomLeft,
              offset: const Offset(0, 6),
              child: Align(
                alignment: Alignment.topLeft,
                child: Focus(
                  focusNode: _focus,
                  onKeyEvent: (node, e) {
                    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                      _close();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Container(
                    key: ValueKey('menu-${widget.label}'),
                    width: 200,
                    padding: const EdgeInsets.all(TickityThemeTokens.s2),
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
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            TickityThemeTokens.s3,
                            TickityThemeTokens.s2,
                            TickityThemeTokens.s3,
                            TickityThemeTokens.s2,
                          ),
                          child: Text(widget.label, style: t.small.copyWith(color: t.textFaint)),
                        ),
                        for (final (value, name) in widget.options)
                          _MenuItem(
                            key: ValueKey('option-$name'),
                            label: name,
                            checked: value == widget.value,
                            onTap: () {
                              _close();
                              widget.onSelect(value);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        child: TFilterChip(label: '${widget.label}: $current', active: false, chevron: true, onTap: _toggle),
      ),
    );
  }
}

class _MenuItem extends StatefulWidget {
  const _MenuItem({super.key, required this.label, required this.checked, required this.onTap});
  final String label;
  final bool checked;
  final VoidCallback onTap;

  @override
  State<_MenuItem> createState() => _MenuItemState();
}

class _MenuItemState extends State<_MenuItem> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              Expanded(child: TText(widget.label, color: widget.checked ? t.text : t.textDim)),
              if (widget.checked)
                Text(
                  '✓',
                  style: t.body.copyWith(color: t.accent, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small down chevron (a chooser opens below), drawn so it sits centered beside text.
class TChevronDown extends StatelessWidget {
  /// Creates the chevron.
  const TChevronDown({super.key, required this.color, this.size = 10});

  /// Stroke color.
  final Color color;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _ChevronDownPainter(color)),
  );
}

class _ChevronDownPainter extends CustomPainter {
  _ChevronDownPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawPath(
      Path()
        ..moveTo(w * .18, w * .36)
        ..lineTo(w * .5, w * .66)
        ..lineTo(w * .82, w * .36),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronDownPainter old) => old.color != color;
}
