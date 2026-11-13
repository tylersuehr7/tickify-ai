// The glyphs on the Library's menu: new document, new folder, rename, move to trash.
part of 'library_page.dart';

/// What a [_MenuGlyph] shows.
enum _Glyph { newDocument, newFolder, rename, trash }

/// A menu item's glyph, before its label, in the same line style as the sidebar's.
class _MenuGlyph extends StatelessWidget {
  const _MenuGlyph(this.glyph);
  final _Glyph glyph;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox.square(dimension: 16, child: CustomPaint(painter: _MenuGlyphPainter(glyph, t.textDim)));
  }
}

class _MenuGlyphPainter extends CustomPainter {
  _MenuGlyphPainter(this.glyph, this.color);
  final _Glyph glyph;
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
      case _Glyph.newDocument:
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
      case _Glyph.newFolder:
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
      case _Glyph.rename:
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
      case _Glyph.trash:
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
    }
  }

  @override
  bool shouldRepaint(_MenuGlyphPainter old) => old.glyph != glyph || old.color != color;
}
