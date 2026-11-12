// The Start view's scenery: the drifting backdrop, the dot grid, the floating mark, the mock issue cards.
part of 'start_view.dart';

/// The app's mark (a ticket with a check on an accent tile), floating gently over a glow.
class _FloatingMark extends StatelessWidget {
  const _FloatingMark({required this.motion, required this.accent});
  final Animation<double> motion;
  final Color accent;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    builder: (context, child) =>
        Transform.translate(offset: Offset(0, math.sin(motion.value * 2 * math.pi * 3) * 5), child: child),
    child: SizedBox(
      key: const ValueKey('start-mark'),
      width: 132,
      height: 132,
      child: CustomPaint(painter: _MarkPainter(accent)),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // The glow.
    canvas.drawCircle(
      c,
      size.width * .62,
      Paint()
        ..shader = RadialGradient(colors: [accent.withValues(alpha: .38), accent.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.width * .62)),
    );
    // The tile.
    const side = 92.0;
    final tile = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: side, height: side),
      const Radius.circular(26),
    );
    canvas.drawRRect(
      tile.shift(const Offset(0, 10)),
      Paint()
        ..color = accent.withValues(alpha: .45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(accent, const Color(0xFFFFFFFF), .22)!,
            Color.lerp(accent, const Color(0xFF0B0820), .45)!,
          ],
        ).createShader(tile.outerRect),
    );
    canvas.drawRRect(
      tile.deflate(.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x40FFFFFF),
    );
    // A tilted ticket with notches and a check.
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(-.14);
    const tw = 54.0, th = 40.0;
    final ticket = Path()
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-tw / 2, -th / 2, tw, th), const Radius.circular(7)));
    final notches = Path()
      ..addOval(Rect.fromCircle(center: const Offset(-tw / 2, 4), radius: 5))
      ..addOval(Rect.fromCircle(center: const Offset(tw / 2, 4), radius: 5));
    canvas.drawPath(Path.combine(PathOperation.difference, ticket, notches), Paint()..color = const Color(0xFFFFFFFF));
    final dash = Paint()
      ..color = accent.withValues(alpha: .35)
      ..strokeWidth = 1.4;
    for (var x = -tw / 2 + 9; x < tw / 2 - 6; x += 6) {
      canvas.drawLine(Offset(x, 4), Offset(x + 3, 4), dash);
    }
    canvas.drawPath(
      Path()
        ..moveTo(-9, -8)
        ..lineTo(-3, -2)
        ..lineTo(9, -13),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final line = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(-16, 11), const Offset(12, 11), line)
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.accent != accent;
}

/// A miniature issue card: a status ring, a title bar and a meta line.
class _MockCard extends StatelessWidget {
  const _MockCard({required this.status, required this.line});
  final String status;
  final double line;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    Widget bar(double w, double h, Color c) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(h)),
    );
    return Opacity(
      opacity: .8,
      child: Container(
        width: 210,
        padding: const EdgeInsets.all(ThemeTokens.s4),
        decoration: BoxDecoration(
          color: t.raised.withValues(alpha: .8),
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 12))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StatusIcon(status),
                const SizedBox(width: ThemeTokens.s3),
                bar(210 * line - 70, 7, t.text.withValues(alpha: .55)),
              ],
            ),
            const SizedBox(height: ThemeTokens.s3),
            Row(
              children: [
                bar(34, 5, t.textFaint.withValues(alpha: .6)),
                const SizedBox(width: ThemeTokens.s2),
                bar(48, 5, t.accent.withValues(alpha: .55)),
                const Spacer(),
                bar(18, 5, t.textFaint.withValues(alpha: .4)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft blobs of the accent and its neighbouring hues, drifting slowly.
class _Backdrop extends CustomPainter {
  _Backdrop(this.t, this.motion) : super(repaint: motion);
  final ThemeTokens t;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = t.brightness == Brightness.dark;
    final a = motion.value * 2 * math.pi;
    final r = math.max(size.width, size.height);
    final blobs = [
      (Offset(.28 + .06 * math.cos(a), .3 + .05 * math.sin(a)), .55, t.accent, dark ? .2 : .16),
      (Offset(.74 + .05 * math.sin(a + 1), .36 + .07 * math.cos(a + 1)), .5, hueShift(t.accent, 48), dark ? .14 : .12),
      (
        Offset(.55 + .07 * math.cos(a + 2.4), .82 + .04 * math.sin(a + 2.4)),
        .6,
        hueShift(t.accent, -52),
        dark ? .12 : .1,
      ),
    ];
    for (final (at, radius, color, alpha) in blobs) {
      final c = Offset(at.dx * size.width, at.dy * size.height);
      canvas.drawCircle(
        c,
        r * radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r * radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.t != t;
}

/// A faint dot grid that fades out toward the edges.
class _DotGrid extends CustomPainter {
  _DotGrid(this.t);
  final ThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 26.0;
    final c = size.center(Offset.zero);
    final reach = size.shortestSide * .75;
    final paint = Paint();
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        final d = (Offset(x, y) - c).distance / reach;
        if (d >= 1) continue;
        paint.color = t.text.withValues(alpha: .07 * (1 - d) * (1 - d));
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.t != t;
}
