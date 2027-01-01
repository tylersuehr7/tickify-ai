import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../widgets.dart';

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
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5 + 4, ThemeTokens.s6, ThemeTokens.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TText(title, kind: TextKind.title),
                if (subtitle != null) ...[const SizedBox(height: ThemeTokens.s1), TText(subtitle!, kind: TextKind.dim)],
              ],
            ),
          ),
          for (final a in actions) ...[const SizedBox(width: ThemeTokens.s3), a],
        ],
      ),
    );
  }
}

/// The bar of a list view, under its [PageHeader] or tabs, with a line below it: quick filters ([filters]) at the
/// left; at the right, how many are shown ([count]) and the view's own controls ([trailing]: grouping, List/Board,
/// status tabs). The same on every list (issues, projects, documents), so their controls sit in the same place.
class ListToolbar extends StatelessWidget {
  /// Creates the bar.
  const ListToolbar({super.key, this.filters, this.count, this.trailing = const []});

  /// Toggles that narrow the list, at the left; they scroll sideways when the bar is narrow.
  final List<Widget>? filters;

  /// How many are shown ("3 issues"), before [trailing].
  final String? count;

  /// Controls at the right, in order.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
          child: Row(
            children: [
              if (filters case final f? when f.isNotEmpty) ...[
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(mainAxisSize: MainAxisSize.min, children: f),
                  ),
                ),
                // Room between a toggle cut short by a narrow bar and what follows it.
                if (count != null || trailing.isNotEmpty) const SizedBox(width: ThemeTokens.s4),
              ] else
                const Spacer(),
              if (count != null) ...[
                TText(count!, kind: TextKind.small, key: const ValueKey('list-count')),
                if (trailing.isNotEmpty) const SizedBox(width: ThemeTokens.s4),
              ],
              for (final (k, w) in trailing.indexed) ...[if (k > 0) const SizedBox(width: ThemeTokens.s3), w],
            ],
          ),
        ),
        const TDivider(),
      ],
    );
  }
}

/// A list's column headings: a band under its [ListToolbar] (or header), with a line below it, the same on every
/// list. [children] are the headings, laid out as the rows' cells; [padding] lines them up with the rows.
class ListColumnHeads extends StatelessWidget {
  /// Creates the band.
  const ListColumnHeads({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
  });

  /// The headings, in a row.
  final List<Widget> children;

  /// Where they start and end.
  final EdgeInsetsGeometry padding;

  /// The style of a heading.
  static TextStyle styleOf(BuildContext context) {
    final t = TickifyTheme.of(context);
    return t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
  }

  @override
  Widget build(BuildContext context) => Container(
    height: 30,
    padding: padding,
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: TickifyTheme.of(context).border)),
    ),
    child: Row(children: children),
  );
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
