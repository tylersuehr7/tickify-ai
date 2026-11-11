import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/nav.dart';

/// The top of a list page: a title with a line under it, and actions at the right.
class PageHeader extends StatelessWidget {
  /// Creates the header.
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  /// The page title.
  final String title;

  /// What it lists, dimmed.
  final String? subtitle;

  /// Buttons at the right.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TickityThemeTokens.s6,
        TickityThemeTokens.s5 + 4,
        TickityThemeTokens.s6,
        TickityThemeTokens.s4,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TText(title, kind: TextKind.title),
                if (subtitle != null) ...[
                  const SizedBox(height: TickityThemeTokens.s1),
                  TText(subtitle!, kind: TextKind.dim),
                ],
              ],
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: TickityThemeTokens.s3), a],
        ],
      ),
    );
  }
}

/// A row of controls under a [PageHeader]: [filter] at the left, [trailing] at the right, a hairline below.
class FilterRow extends StatelessWidget {
  /// Creates the row.
  const FilterRow({super.key, required this.filter, this.chips, this.trailing});

  /// The filter field.
  final Widget filter;

  /// Quick filters after the field.
  final Widget? chips;

  /// Content at the right.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6, vertical: TickityThemeTokens.s3),
      child: Row(
        children: [
          SizedBox(width: 260, child: filter),
          if (chips != null) ...[const SizedBox(width: TickityThemeTokens.s4), chips!],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// A glyph for a document: a page with a folded corner and text lines.
class DocGlyph extends StatelessWidget {
  /// Creates the glyph.
  const DocGlyph({super.key, required this.color, this.size = 16});

  /// Stroke color.
  final Color color;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _DocPainter(color)),
  );
}

class _DocPainter extends CustomPainter {
  _DocPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(w * .22, 1.5)
        ..lineTo(w * .62, 1.5)
        ..lineTo(w * .82, w * .3)
        ..lineTo(w * .82, w - 1.5)
        ..lineTo(w * .22, w - 1.5)
        ..close(),
      stroke,
    );
    canvas.drawLine(Offset(w * .36, w * .55), Offset(w * .68, w * .55), stroke);
    canvas.drawLine(Offset(w * .36, w * .75), Offset(w * .6, w * .75), stroke);
  }

  @override
  bool shouldRepaint(_DocPainter old) => old.color != color;
}

/// "‹ Back" with its shortcut, at the top of a details page. It shows only when there is somewhere to go back to, and
/// goes there (the same as Esc and the arrow in the sidebar).
class BackLink extends StatefulWidget {
  /// Creates the link.
  const BackLink({super.key, required this.nav, this.padding = EdgeInsets.zero});

  /// Navigation.
  final Nav nav;

  /// Space around it.
  final EdgeInsets padding;

  @override
  State<BackLink> createState() => _BackLinkState();
}

class _BackLinkState extends State<BackLink> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: widget.nav,
      builder: (context, _) {
        if (!widget.nav.canGoBack) return const SizedBox.shrink();
        final color = _hover ? t.text : t.textDim;
        return Padding(
          padding: widget.padding,
          child: Align(
            alignment: Alignment.centerLeft,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                key: const ValueKey('back'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.nav.back,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(dimension: 14, child: CustomPaint(painter: ChevronPainter(color, left: true))),
                    const SizedBox(width: TickityThemeTokens.s2),
                    Text(
                      'Back',
                      style: t.small.copyWith(color: color, fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(width: TickityThemeTokens.s3),
                    const TKbd('esc'),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A chevron: ‹ ([left]) or ›.
class ChevronPainter extends CustomPainter {
  /// Creates the painter.
  ChevronPainter(this.color, {required this.left, this.stroke = 1.6});

  /// Stroke color.
  final Color color;

  /// Which way it points.
  final bool left;

  /// Stroke width.
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final x0 = left ? w * .62 : w * .38, x1 = left ? w * .36 : w * .64;
    canvas.drawPath(
      Path()
        ..moveTo(x0, w * .22)
        ..lineTo(x1, w * .5)
        ..lineTo(x0, w * .78),
      paint,
    );
  }

  @override
  bool shouldRepaint(ChevronPainter old) => old.color != color || old.left != left;
}
