/// Copying something to the clipboard: the button, and its glyph.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// A small copy button: two overlapping pages, which turn into a tick for a moment once copied. Hidden (and not
/// clickable) unless [visible], as on a block's hover; a copy just made stays shown until its tick goes.
class CopyButton extends StatefulWidget {
  /// Creates the button.
  const CopyButton({super.key, required this.label, required this.onCopy, this.visible = true});

  /// What it copies, for screen readers ("Copy block", "Copy path").
  final String label;

  /// Copies.
  final Future<void> Function() onCopy;

  /// Whether it shows.
  final bool visible;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  var _hover = false, _copied = false;
  Timer? _reset;

  Future<void> _copy() async {
    await widget.onCopy();
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final shown = widget.visible || _copied;
    return MouseRegion(
      cursor: shown ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: shown ? _copy : null,
        child: Semantics(
          label: _copied ? 'Copied' : widget.label,
          button: true,
          child: AnimatedOpacity(
            duration: ThemeTokens.quick,
            opacity: shown ? 1 : 0,
            child: Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: _hover ? t.hover : null, borderRadius: BorderRadius.circular(4)),
              child: CustomPaint(
                painter: CopyGlyphPainter(_copied ? t.success : (_hover ? t.textDim : t.textFaint), copied: _copied),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two overlapping rounded pages (copy), or a tick (copied).
class CopyGlyphPainter extends CustomPainter {
  /// Creates the painter.
  CopyGlyphPainter(this.color, {required this.copied});

  /// Stroke color.
  final Color color;

  /// Whether to draw the tick.
  final bool copied;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (copied) {
      canvas.drawPath(
        Path()
          ..moveTo(w * .15, w * .55)
          ..lineTo(w * .4, w * .8)
          ..lineTo(w * .88, w * .25),
        stroke,
      );
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .32, w * .32, w * .62, w * .62), const Radius.circular(2)),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .2, w * .68)
        ..lineTo(w * .14, w * .68)
        ..arcToPoint(Offset(w * .06, w * .6), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .06, w * .14)
        ..arcToPoint(Offset(w * .14, w * .06), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .6, w * .06)
        ..arcToPoint(Offset(w * .68, w * .14), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .68, w * .2),
      stroke,
    );
  }

  @override
  bool shouldRepaint(CopyGlyphPainter old) => old.color != color || old.copied != copied;
}
