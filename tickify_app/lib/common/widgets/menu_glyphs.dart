import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// What a [MenuGlyph] shows.
enum MenuGlyphKind {
  /// A page with a plus.
  newDocument,

  /// A folder with a plus.
  newFolder,

  /// A pencil.
  rename,

  /// A bin.
  trash,

  /// A box with an arrow leaving it (Show in its folder).
  reveal,

  /// Two chain links (Copy link).
  link,
}

/// A menu item's glyph, before its label, in the same line style as the sidebar's.
class MenuGlyph extends StatelessWidget {
  /// Creates the glyph.
  const MenuGlyph(this.glyph, {super.key});

  /// Which glyph.
  final MenuGlyphKind glyph;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox.square(dimension: 16, child: CustomPaint(painter: _MenuGlyphPainter(glyph, t.textDim)));
  }
}

class _MenuGlyphPainter extends CustomPainter {
  _MenuGlyphPainter(this.glyph, this.color);
  final MenuGlyphKind glyph;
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
    // A small plus at the bottom right, for the two "new" glyphs.
    void plus() {
      final c = Offset(w * .78, w * .78);
      canvas
        ..drawLine(c.translate(-w * .16, 0), c.translate(w * .16, 0), stroke)
        ..drawLine(c.translate(0, -w * .16), c.translate(0, w * .16), stroke);
    }

    switch (glyph) {
      case MenuGlyphKind.newDocument:
        // A page with a folded corner, open at the bottom right for the plus.
        canvas.drawPath(
          Path()
            ..moveTo(w * .56, w - 1.5)
            ..lineTo(w * .16, w - 1.5)
            ..lineTo(w * .16, 1.5)
            ..lineTo(w * .54, 1.5)
            ..lineTo(w * .76, w * .24)
            ..lineTo(w * .76, w * .5),
          stroke,
        );
        plus();
      case MenuGlyphKind.newFolder:
        canvas.drawPath(
          Path()
            ..moveTo(w * .54, w * .8)
            ..lineTo(1.5, w * .8)
            ..lineTo(1.5, w * .18)
            ..lineTo(w * .36, w * .18)
            ..lineTo(w * .46, w * .3)
            ..lineTo(w - 1.5, w * .3)
            ..lineTo(w - 1.5, w * .5),
          stroke,
        );
        plus();
      case MenuGlyphKind.rename:
        // A pencil, point at the bottom left.
        canvas
          ..drawPath(
            Path()
              ..moveTo(w * .2, w * .8)
              ..lineTo(w * .24, w * .6)
              ..lineTo(w * .68, w * .16)
              ..lineTo(w * .84, w * .32)
              ..lineTo(w * .4, w * .76)
              ..close(),
            stroke,
          )
          ..drawLine(Offset(w * .58, w * .26), Offset(w * .74, w * .42), stroke);
      case MenuGlyphKind.trash:
        // A bin with its lid and handle.
        canvas
          ..drawLine(Offset(w * .14, w * .26), Offset(w * .86, w * .26), stroke)
          ..drawPath(
            Path()
              ..moveTo(w * .38, w * .26)
              ..lineTo(w * .38, w * .14)
              ..lineTo(w * .62, w * .14)
              ..lineTo(w * .62, w * .26),
            stroke,
          )
          ..drawPath(
            Path()
              ..moveTo(w * .24, w * .26)
              ..lineTo(w * .3, w - 1.5)
              ..lineTo(w * .7, w - 1.5)
              ..lineTo(w * .76, w * .26),
            stroke,
          )
          ..drawLine(Offset(w * .44, w * .44), Offset(w * .44, w * .72), stroke)
          ..drawLine(Offset(w * .56, w * .44), Offset(w * .56, w * .72), stroke);
      case MenuGlyphKind.reveal:
        // A box with an arrow leaving it at the top right: show where it is.
        canvas
          ..drawPath(
            Path()
              ..moveTo(w * .5, w * .2)
              ..lineTo(w * .2, w * .2)
              ..lineTo(w * .2, w * .8)
              ..lineTo(w * .8, w * .8)
              ..lineTo(w * .8, w * .5),
            stroke,
          )
          ..drawLine(Offset(w * .48, w * .52), Offset(w * .86, w * .14), stroke)
          ..drawPath(
            Path()
              ..moveTo(w * .62, w * .14)
              ..lineTo(w * .86, w * .14)
              ..lineTo(w * .86, w * .38),
            stroke,
          );
      case MenuGlyphKind.link:
        // Two links of a chain, on the diagonal.
        void link(Offset c) {
          canvas
            ..save()
            ..translate(c.dx, c.dy)
            ..rotate(-math.pi / 4)
            ..drawRRect(
              RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: w * .5, height: w * .26),
                Radius.circular(w * .13),
              ),
              stroke,
            )
            ..restore();
        }
        link(Offset(w * .36, w * .64));
        link(Offset(w * .64, w * .36));
    }
  }

  @override
  bool shouldRepaint(_MenuGlyphPainter old) => old.glyph != glyph || old.color != color;
}
