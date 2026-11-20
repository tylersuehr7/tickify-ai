import 'package:flutter/widgets.dart';

import '../common/markdown/prose_style.dart';
import '../common/theme.dart';

/// A page's title that is also the way to change it: it reads as the title, and under the pointer it is a button (a
/// soft fill, a pencil after the words) that opens the rename field. Plain text where it can't be changed.
class TitleButton extends StatefulWidget {
  /// Creates the button showing [title]; [onRename] opens the field, null where renaming isn't possible.
  const TitleButton(this.title, {super.key, required this.onRename});

  /// The title.
  final String title;

  /// Opens the rename field.
  final VoidCallback? onRename;

  @override
  State<TitleButton> createState() => _TitleButtonState();
}

class _TitleButtonState extends State<TitleButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final title = NoteTitle(widget.title, maxLines: 2);
    if (widget.onRename == null) return title;
    return Semantics(
      button: true,
      label: 'Rename ${widget.title}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onRename,
          // The fill reaches past the words without moving them: the title lines up with what is under it.
          child: Transform.translate(
            offset: const Offset(-ThemeTokens.s3, 0),
            child: AnimatedContainer(
              duration: ThemeTokens.quick,
              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: 2),
              decoration: BoxDecoration(
                color: _hover ? t.hover : const Color(0x00000000),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: title),
                  const SizedBox(width: ThemeTokens.s3),
                  AnimatedOpacity(
                    duration: ThemeTokens.quick,
                    opacity: _hover ? 1 : 0,
                    child: SizedBox.square(dimension: 14, child: CustomPaint(painter: _PencilPainter(t.textDim))),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PencilPainter extends CustomPainter {
  _PencilPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 14;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(9.6 * u, 2.2 * u)
        ..lineTo(11.8 * u, 4.4 * u)
        ..lineTo(5 * u, 11.2 * u)
        ..lineTo(2.4 * u, 11.6 * u)
        ..lineTo(2.8 * u, 9 * u)
        ..close(),
      paint,
    );
    canvas.drawLine(Offset(8.2 * u, 3.6 * u), Offset(10.4 * u, 5.8 * u), paint);
  }

  @override
  bool shouldRepaint(_PencilPainter old) => old.color != color;
}
