import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';

/// The Problems page with nothing to fix: a drawn "all clear" scene (a glowing badge with a check, orbit rings,
/// sparkles), a title and a line, easing in.
class AllClear extends StatelessWidget {
  /// Creates the empty state; [files] is how many files were checked.
  const AllClear({super.key, required this.files});

  /// Files linted.
  final int files;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Center(
      key: const ValueKey('all-clear'),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: child),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 260, height: 190, child: CustomPaint(painter: _AllClearPainter(t))),
            const SizedBox(height: TickityThemeTokens.s4),
            Text('All clear', style: t.title.copyWith(fontSize: 22)),
            const SizedBox(height: TickityThemeTokens.s3),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                'Every note follows the format. If something drifts, an edit in Obsidian or an agent\'s write, it shows up here.',
                textAlign: TextAlign.center,
                style: t.dim,
              ),
            ),
            const SizedBox(height: TickityThemeTokens.s4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s2),
              decoration: BoxDecoration(color: t.accent.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
              child: Text(
                '$files ${files == 1 ? 'file' : 'files'} checked',
                style: t.small.copyWith(color: t.accent, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AllClearPainter extends CustomPainter {
  _AllClearPainter(this.t);
  final TickityThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    // Everything follows the accent: the badge in it, the planets and sparkles in its neighbouring hues.
    final green = t.accent, teal = _hue(t.accent, 34);
    final warm = _hue(t.accent, -48), cool = _hue(t.accent, 70);

    // A soft glow.
    canvas.drawCircle(
      c,
      size.height * .55,
      Paint()
        ..shader = RadialGradient(colors: [green.withValues(alpha: .22), green.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.height * .55)),
    );

    // Orbit rings, the outer one dashed.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(c, 62, ring..color = green.withValues(alpha: .22));
    const dashes = 36;
    for (var k = 0; k < dashes; k++) {
      final a = k * 2 * math.pi / dashes;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 86),
        a,
        math.pi / dashes,
        false,
        ring..color = t.textFaint.withValues(alpha: .35),
      );
    }

    // Planets on the rings.
    void dot(double radius, double angle, double r, Color color) =>
        canvas.drawCircle(c + Offset(math.cos(angle), math.sin(angle)) * radius, r, Paint()..color = color);
    dot(62, -2.4, 4, teal);
    dot(86, -0.55, 5, warm);
    dot(86, 2.45, 3.5, cool);
    dot(62, 0.9, 3, green);

    // Sparkles: four-point stars.
    void sparkle(Offset at, double r, Color color) {
      final p = Path()
        ..moveTo(at.dx, at.dy - r)
        ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
        ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
        ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
        ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - r)
        ..close();
      canvas.drawPath(p, Paint()..color = color);
    }

    sparkle(c + const Offset(-98, -44), 7, warm.withValues(alpha: .9));
    sparkle(c + const Offset(104, 30), 6, teal.withValues(alpha: .9));
    sparkle(c + const Offset(70, -70), 4, green);
    sparkle(c + const Offset(-74, 64), 4.5, cool);

    // The badge: a rounded square with a gradient, a shadow, a highlight and a check.
    const side = 76.0;
    final badge = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: side, height: side),
      const Radius.circular(24),
    );
    canvas.drawRRect(
      badge.shift(const Offset(0, 8)),
      Paint()
        ..color = green.withValues(alpha: .35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawRRect(
      badge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(green, const Color(0xFFFFFFFF), .18)!, teal],
        ).createShader(badge.outerRect),
    );
    canvas.drawRRect(
      badge.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x40FFFFFF),
    );
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 17, c.dy + 1)
        ..lineTo(c.dx - 5, c.dy + 13)
        ..lineTo(c.dx + 18, c.dy - 12),
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// [c] turned [degrees] round the colour wheel.
  static Color _hue(Color c, double degrees) {
    final h = HSLColor.fromColor(c);
    return h.withHue((h.hue + degrees) % 360).toColor();
  }

  @override
  bool shouldRepaint(_AllClearPainter old) => old.t != t;
}
