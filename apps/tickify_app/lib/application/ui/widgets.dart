import 'dart:math' as math;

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

/// A status glyph: dashed ring (Backlog), ring (Todo), half (In Progress), three-quarters (In Review), filled with a
/// check (Done), ring with a cross (Canceled); unknown statuses get a question ring.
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
      'Backlog' => t.textFaint,
      'Todo' => t.textDim,
      'In Progress' => t.warning,
      'In Review' => t.info,
      'Done' => t.success,
      'Canceled' => t.textFaint,
      _ => t.danger,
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
      case 'Backlog':
        for (var k = 0; k < 8; k++) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: r), k * math.pi / 4, math.pi / 8, false, ring);
        }
      case 'In Progress' || 'In Review':
        canvas.drawCircle(c, r, ring);
        final sweep = status == 'In Progress' ? math.pi : 1.5 * math.pi;
        canvas.drawArc(Rect.fromCircle(center: c, radius: r - 2.5), -math.pi / 2, sweep, true, fill);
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

/// A single-line text input on `EditableText`, with a placeholder and a focus ring.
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

  @override
  State<TInput> createState() => _TInputState();
}

class _TInputState extends State<TInput> {
  late final _controller = widget.controller ?? TextEditingController();
  late final _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    if (widget.focusNode == null) _focus.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return AnimatedContainer(
      duration: TickityThemeTokens.quick,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4 - 1),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: _focus.hasFocus ? t.accent : t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
        boxShadow: _focus.hasFocus ? [BoxShadow(color: t.accent.withValues(alpha: .22), spreadRadius: 3)] : null,
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_controller.text.isEmpty) Text(widget.placeholder, style: t.body.copyWith(color: t.textFaint)),
          EditableText(
            controller: _controller,
            focusNode: _focus,
            autofocus: widget.autofocus,
            style: t.body,
            cursorColor: t.accent,
            backgroundCursorColor: t.textFaint,
            selectionColor: t.selected,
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
