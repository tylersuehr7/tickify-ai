import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../application/ui/motion.dart';
import '../application/ui/theme.dart';

/// What an [EmptyScene] shows in its badge.
enum SceneKind {
  /// Problems with nothing to fix: a check.
  allClear,

  /// Triage with nothing in it: an empty tray.
  triage,

  /// Needs attention with nothing waiting: a mug, steaming.
  rest,

  /// A list of issues with none: a status ring, half done.
  issues,

  /// No projects: stacked layers.
  projects,

  /// No documents: a page with its corner folded.
  documents,

  /// No milestones: a flag.
  milestones,
}

/// An empty page that feels finished rather than broken: a drawn scene (a glowing badge in the accent, orbit rings,
/// planets and sparkles in its neighbouring hues), a title, a line and an optional footer, easing in. The badge
/// floats gently when ambient motion is on.
class EmptyScene extends StatefulWidget {
  /// Creates the scene.
  const EmptyScene({super.key, required this.kind, required this.title, required this.message, this.footer});

  /// The badge.
  final SceneKind kind;

  /// What is empty, said kindly ("All clear").
  final String title;

  /// One or two lines on why, or what comes next.
  final String message;

  /// Below the message (a count, a button).
  final Widget? footer;

  @override
  State<EmptyScene> createState() => _EmptySceneState();
}

class _EmptySceneState extends State<EmptyScene> with SingleTickerProviderStateMixin {
  // One loop is 24s; every motion in the scene repeats a whole number of times per loop, so the wrap from the end
  // back to the start is seamless.
  late final _float = AnimationController(vsync: this, duration: const Duration(seconds: 24));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ambientMotion(context)) {
      if (!_float.isAnimating) _float.repeat();
    } else {
      _float.stop();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TickityThemeTokens.s5),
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
              SizedBox(width: 260, height: 190, child: CustomPaint(painter: ScenePainter(t, widget.kind, _float))),
              const SizedBox(height: TickityThemeTokens.s4),
              Text(widget.title, style: t.title.copyWith(fontSize: 22)),
              const SizedBox(height: TickityThemeTokens.s3),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Text(widget.message, textAlign: TextAlign.center, style: t.dim),
              ),
              if (widget.footer != null) ...[const SizedBox(height: TickityThemeTokens.s4), widget.footer!],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small accent pill under a scene ("214 files checked").
class ScenePill extends StatelessWidget {
  /// Creates the pill.
  const ScenePill(this.text, {super.key});

  /// What it says.
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s2),
      decoration: BoxDecoration(color: t.accent.withValues(alpha: .1), borderRadius: BorderRadius.circular(99)),
      child: Text(
        text,
        style: t.small.copyWith(color: t.accent, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// The scene: everything follows the accent, the badge in it, the planets and sparkles in its neighbouring hues.
class ScenePainter extends CustomPainter {
  /// Creates the painter; [float] (0–1, repeating) bobs the badge.
  ScenePainter(this.t, this.kind, this.float) : super(repaint: float);

  /// Colours.
  final TickityThemeTokens t;

  /// The badge.
  final SceneKind kind;

  /// The float phase.
  final Animation<double> float;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final main = t.accent, teal = hueShift(t.accent, 34);
    final warm = hueShift(t.accent, -48), cool = hueShift(t.accent, 70);

    // A soft glow.
    canvas.drawCircle(
      c,
      size.height * .55,
      Paint()
        ..shader = RadialGradient(colors: [main.withValues(alpha: .22), main.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.height * .55)),
    );

    // Orbit rings, the outer one dashed; the planets turn with the float.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(c, 62, ring..color = main.withValues(alpha: .22));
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
    final turn = float.value * 2 * math.pi; // one slow revolution per loop
    void dot(double radius, double angle, double r, Color color) => canvas.drawCircle(
      c + Offset(math.cos(angle + turn), math.sin(angle + turn)) * radius,
      r,
      Paint()..color = color,
    );
    dot(62, -2.4, 4, teal);
    dot(86, -0.55, 5, warm);
    dot(86, 2.45, 3.5, cool);
    dot(62, 0.9, 3, main);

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

    final twinkle = .75 + .25 * math.sin(float.value * 2 * math.pi * 8);
    sparkle(c + const Offset(-98, -44), 7 * twinkle, warm.withValues(alpha: .9));
    sparkle(c + const Offset(104, 30), 6, teal.withValues(alpha: .9));
    sparkle(c + const Offset(70, -70), 4, main);
    sparkle(c + const Offset(-74, 64), 4.5 * (1.75 - twinkle), cool);

    // The badge: a rounded square with a gradient, a shadow, a highlight, and the kind's glyph.
    final b = c + Offset(0, math.sin(float.value * 2 * math.pi * 4) * 4);
    const side = 76.0;
    final badge = RRect.fromRectAndRadius(
      Rect.fromCenter(center: b, width: side, height: side),
      const Radius.circular(24),
    );
    canvas.drawRRect(
      badge.shift(const Offset(0, 8)),
      Paint()
        ..color = main.withValues(alpha: .35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawRRect(
      badge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(main, const Color(0xFFFFFFFF), .18)!, teal],
        ).createShader(badge.outerRect),
    );
    canvas.drawRRect(
      badge.deflate(1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x40FFFFFF),
    );
    final white = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (kind) {
      case SceneKind.allClear:
        canvas.drawPath(
          Path()
            ..moveTo(b.dx - 17, b.dy + 1)
            ..lineTo(b.dx - 5, b.dy + 13)
            ..lineTo(b.dx + 18, b.dy - 12),
          white..strokeWidth = 6,
        );
      case SceneKind.triage:
        // A tray, and an arrow coming down into it.
        white.strokeWidth = 4;
        canvas
          ..drawPath(
            Path()
              ..moveTo(b.dx - 20, b.dy + 2)
              ..lineTo(b.dx - 20, b.dy + 16)
              ..lineTo(b.dx + 20, b.dy + 16)
              ..lineTo(b.dx + 20, b.dy + 2)
              ..moveTo(b.dx - 20, b.dy + 4)
              ..lineTo(b.dx - 8, b.dy + 4)
              ..lineTo(b.dx - 5, b.dy + 9)
              ..lineTo(b.dx + 5, b.dy + 9)
              ..lineTo(b.dx + 8, b.dy + 4)
              ..lineTo(b.dx + 20, b.dy + 4),
            white,
          )
          ..drawLine(Offset(b.dx, b.dy - 18), Offset(b.dx, b.dy - 2), white)
          ..drawPath(
            Path()
              ..moveTo(b.dx - 7, b.dy - 9)
              ..lineTo(b.dx, b.dy - 2)
              ..lineTo(b.dx + 7, b.dy - 9),
            white,
          );
      case SceneKind.issues:
        white.strokeWidth = 4;
        canvas
          ..drawCircle(b, 17, white)
          ..drawPath(
            Path()
              ..moveTo(b.dx, b.dy - 10)
              ..arcTo(Rect.fromCircle(center: b, radius: 10), -math.pi / 2, math.pi, false)
              ..close(),
            Paint()..color = const Color(0xFFFFFFFF),
          );
      case SceneKind.projects:
        white.strokeWidth = 4;
        final r = const Radius.circular(6);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.dx - 19, b.dy - 19, 26, 26), r), white)
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.dx - 7, b.dy - 7, 26, 26), r), white);
      case SceneKind.documents:
        white.strokeWidth = 4;
        canvas
          ..drawPath(
            Path()
              ..moveTo(b.dx - 14, b.dy - 20)
              ..lineTo(b.dx + 5, b.dy - 20)
              ..lineTo(b.dx + 15, b.dy - 10)
              ..lineTo(b.dx + 15, b.dy + 20)
              ..lineTo(b.dx - 14, b.dy + 20)
              ..close()
              ..moveTo(b.dx + 4, b.dy - 20)
              ..lineTo(b.dx + 4, b.dy - 9)
              ..lineTo(b.dx + 15, b.dy - 9),
            white,
          )
          ..drawLine(Offset(b.dx - 7, b.dy + 2), Offset(b.dx + 8, b.dy + 2), white..strokeWidth = 3)
          ..drawLine(Offset(b.dx - 7, b.dy + 10), Offset(b.dx + 3, b.dy + 10), white);
      case SceneKind.milestones:
        white.strokeWidth = 4;
        // A pole and a flag that waves a little with the float.
        final wave = math.sin(float.value * 2 * math.pi * 8) * 2;
        canvas
          ..drawLine(Offset(b.dx - 12, b.dy - 20), Offset(b.dx - 12, b.dy + 20), white)
          ..drawPath(
            Path()
              ..moveTo(b.dx - 12, b.dy - 18)
              ..quadraticBezierTo(b.dx + 2, b.dy - 22 + wave, b.dx + 16, b.dy - 16)
              ..lineTo(b.dx + 16, b.dy - 2)
              ..quadraticBezierTo(b.dx + 2, b.dy - 8 + wave, b.dx - 12, b.dy - 4),
            white,
          );
      case SceneKind.rest:
        // A mug with steam.
        white.strokeWidth = 4;
        final cup = RRect.fromRectAndCorners(
          Rect.fromLTWH(b.dx - 17, b.dy - 4, 26, 22),
          bottomLeft: const Radius.circular(8),
          bottomRight: const Radius.circular(8),
        );
        canvas
          ..drawRRect(cup, white)
          ..drawArc(Rect.fromLTWH(b.dx + 4, b.dy + 1, 13, 11), -math.pi / 2, math.pi, false, white);
        final steam = Paint()
          ..color = const Color(0xCCFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        final rise = math.sin(float.value * 2 * math.pi * 8) * 1.5;
        for (final x in [-9.0, -1.0, 7.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(b.dx + x - 4, b.dy - 9 + rise)
              ..quadraticBezierTo(b.dx + x - 7, b.dy - 14 + rise, b.dx + x - 4, b.dy - 18 + rise)
              ..quadraticBezierTo(b.dx + x - 1, b.dy - 22 + rise, b.dx + x - 4, b.dy - 26 + rise),
            steam,
          );
        }
    }
  }

  @override
  bool shouldRepaint(ScenePainter old) => old.t != t || old.kind != kind;
}
