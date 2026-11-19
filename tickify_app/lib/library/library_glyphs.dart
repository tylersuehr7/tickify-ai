// The Library's glyphs: a folder, and the chevron of a row that opens.
part of 'library_page.dart';

/// A folder: a tab and a body, drawn open when its contents show.
class FolderGlyph extends StatelessWidget {
  /// Creates the glyph.
  const FolderGlyph({super.key, required this.color, this.open = false, this.size = 16});

  /// Stroke color.
  final Color color;

  /// Whether it is drawn open.
  final bool open;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _FolderPainter(color, open)),
  );
}

class _FolderPainter extends CustomPainter {
  _FolderPainter(this.color, this.open);
  final Color color;
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final back = Path()
      ..moveTo(1.5, w * .82)
      ..lineTo(1.5, w * .2)
      ..lineTo(w * .38, w * .2)
      ..lineTo(w * .48, w * .32)
      ..lineTo(w - 1.5, w * .32)
      ..lineTo(w - 1.5, w * .82)
      ..close();
    canvas.drawPath(back, stroke);
    if (open) {
      // The front flap, tipped forward.
      canvas.drawPath(
        Path()
          ..moveTo(1.5, w * .82)
          ..lineTo(w * .2, w * .46)
          ..lineTo(w, w * .46)
          ..lineTo(w - 1.5, w * .82),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.color != color || old.open != open;
}

/// A chevron: right when closed, down when open.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.open, required this.color});
  final bool open;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: open ? .25 : 0,
    duration: ThemeTokens.quick,
    child: SizedBox.square(dimension: 16, child: CustomPaint(painter: _ChevronPainter(color))),
  );
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawPath(
      Path()
        ..moveTo(w * .4, w * .28)
        ..lineTo(w * .64, w * .5)
        ..lineTo(w * .4, w * .72),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}
