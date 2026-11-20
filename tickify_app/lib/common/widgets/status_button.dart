/// A value that changes with a click, as a quiet button: a status in a list's Status column, a property in a side
/// panel.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'status_icons.dart';

/// A property's value as a button: a glyph and the value, a soft wash and a hairline under the pointer; [onTap]
/// picks another. Without [onTap] (a read-only workspace) it is plain. Every changeable value in a list's columns
/// and in a side panel is one of these, so they look and behave alike.
class PropertyButton extends StatefulWidget {
  /// Creates the button.
  const PropertyButton({
    super.key,
    this.label,
    this.child,
    required this.onTap,
    this.leading,
    this.empty = false,
    this.strong = false,
    this.color,
    this.maxLines = 1,
    this.semanticLabel,
  }) : assert(label != null || child != null, 'a label or a child');

  /// The value, as text.
  final String? label;

  /// The value, when it is more than text (a few chips); instead of [label].
  final Widget? child;

  /// Picks another; null: not changeable here.
  final VoidCallback? onTap;

  /// A glyph before the value.
  final Widget? leading;

  /// Nothing is set: [label] is a quiet prompt (None, Add…).
  final bool empty;

  /// The value in the text color, a size up: a side panel, where its name sits beside it. Lists keep it dim.
  final bool strong;

  /// The value's color, when it says something (waiting, in the warning color).
  final Color? color;

  /// Lines of [label] before it is cut short.
  final int maxLines;

  /// What a screen reader says; [label] when null.
  final String? semanticLabel;

  @override
  State<PropertyButton> createState() => _PropertyButtonState();
}

class _PropertyButtonState extends State<PropertyButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    final on = enabled && _hover;
    final rest = widget.empty ? t.textFaint : (widget.color ?? (widget.strong ? t.text : t.textDim));
    final style = t.small.copyWith(
      color: on && widget.color == null ? t.text : rest,
      fontSize: widget.strong ? 12 : null,
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          label: widget.semanticLabel ?? widget.label,
          button: enabled,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2, vertical: 3),
            decoration: BoxDecoration(
              color: on ? t.hover : const Color(0x00000000),
              border: Border.all(color: on ? t.border : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              // A glyph stays beside the first line of a value that wraps.
              crossAxisAlignment: widget.maxLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                if (widget.leading != null) ...[
                  Padding(
                    padding: EdgeInsets.only(top: widget.maxLines > 1 ? 1 : 0),
                    child: widget.leading,
                  ),
                  const SizedBox(width: ThemeTokens.s2),
                ],
                Flexible(
                  child:
                      widget.child ??
                      Text(widget.label!, maxLines: widget.maxLines, overflow: TextOverflow.ellipsis, style: style),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A status as a button: its glyph and name; [onTap] picks another. The Library's Status column, an issue list's,
/// and an issue's side panel all use it.
class StatusButton extends StatelessWidget {
  /// Creates the button.
  const StatusButton({
    super.key,
    required this.status,
    required this.onTap,
    this.glyph,
    this.strong = false,
    this.semanticLabel,
  });

  /// The status shown.
  final String status;

  /// The status whose glyph it carries, when not [status]'s own (a document status drawn as an issue status's).
  final String? glyph;

  /// Picks another; null: not changeable here.
  final VoidCallback? onTap;

  /// As [PropertyButton.strong].
  final bool strong;

  /// What a screen reader says; `Status: <status>` when null.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => PropertyButton(
    label: status,
    leading: StatusIcon(glyph ?? status),
    onTap: onTap,
    strong: strong,
    semanticLabel: semanticLabel ?? 'Status: $status',
  );
}

/// A small person: a head over shoulders. Marks what waits on a person (`waiting_on: Human`).
class PersonIcon extends StatelessWidget {
  /// Creates the glyph.
  const PersonIcon({super.key, this.size = 14, this.color});

  /// Its width and height.
  final double size;

  /// Its color; the dim text color when null.
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _PersonPainter(color ?? TickifyTheme.of(context).textDim)),
  );
}

class _PersonPainter extends CustomPainter {
  _PersonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .1
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * .5, w * .32), w * .17, stroke);
    // Shoulders: an arch from one side to the other, open at the bottom.
    canvas.drawPath(
      Path()
        ..moveTo(w * .2, w * .86)
        ..cubicTo(w * .2, w * .56, w * .8, w * .56, w * .8, w * .86),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_PersonPainter old) => old.color != color;
}
