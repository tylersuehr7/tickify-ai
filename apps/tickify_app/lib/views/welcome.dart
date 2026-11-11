import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/motion.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'shell_scope.dart';

/// Whether Home welcomes instead: a workspace you can write that has no issue yet.
bool showsWelcome(Workspace ws) => ws.info.writable && ws.issues.isEmpty;

/// A new workspace's first steps, as a journey: a team, a project, the first issue. The path between them fills as
/// each is done; the next one glows, and its button is the primary one. It stays until the first issue exists.
class WorkspaceWelcome extends StatefulWidget {
  /// Creates the welcome for [ws].
  const WorkspaceWelcome({super.key, required this.ws});

  /// The workspace.
  final Workspace ws;

  @override
  State<WorkspaceWelcome> createState() => _WorkspaceWelcomeState();
}

class _WorkspaceWelcomeState extends State<WorkspaceWelcome> with TickerProviderStateMixin {
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..forward();
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ambientMotion(context)) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Widget _enter(double from, double to, Widget child) {
    final a = CurvedAnimation(
      parent: _intro,
      curve: Interval(from, to, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: a,
      builder: (context, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, 14 * (1 - a.value)), child: child),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = widget.ws;
    final commands = ShellCommands.of(context);
    final done = [ws.teams.isNotEmpty, ws.projects.isNotEmpty, ws.issues.isNotEmpty];
    final current = done.indexOf(false);
    final hasTeam = done[0];
    final steps = [
      (
        'Make a team',
        'A product or area of work. Its key starts every issue ID, like TAI-001.',
        'New team',
        'welcome-team',
        commands?.newTeam,
      ),
      (
        'Start a project',
        'A push toward a goal: an overview to write, milestones, and the issues to get there.',
        'New project',
        'welcome-project',
        hasTeam ? () => commands?.newProject() : null,
      ),
      (
        'Add the first issue',
        'A piece of work with criteria to check. You, or an agent, can pick it up from here.',
        'New issue',
        'welcome-issue',
        hasTeam ? commands?.newIssue : null,
      ),
    ];
    return Column(
      key: const ValueKey('welcome'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _enter(0, .5, _Journey(done: done, current: current, pulse: _pulse)),
        const SizedBox(height: TickityThemeTokens.s6),
        _enter(
          .15,
          .6,
          Text(
            ws.info.title == null ? 'Welcome' : 'Welcome to ${ws.info.title}',
            textAlign: TextAlign.center,
            style: t.title.copyWith(fontSize: 30, letterSpacing: -.8),
          ),
        ),
        const SizedBox(height: TickityThemeTokens.s3),
        _enter(
          .22,
          .66,
          Text(
            'Three steps to your first tracked work. It all stays as plain Markdown in this folder.',
            textAlign: TextAlign.center,
            style: t.dim.copyWith(fontSize: 14),
          ),
        ),
        const SizedBox(height: TickityThemeTokens.s6),
        for (final (k, (title, line, button, key, onTap)) in steps.indexed)
          _enter(
            .3 + k * .1,
            .75 + k * .08,
            Padding(
              padding: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
              child: _Step(
                key: ValueKey('welcome-step-${k + 1}'),
                number: k + 1,
                title: title,
                line: line,
                done: done[k],
                current: k == current,
                action: done[k]
                    ? null
                    : TButton(
                        button,
                        key: ValueKey(key),
                        kind: k == current ? ButtonKind.primary : ButtonKind.secondary,
                        onPressed: onTap,
                      ),
              ),
            ),
          ),
        const SizedBox(height: TickityThemeTokens.s4),
        _enter(
          .7,
          1,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Find anything with', style: t.small.copyWith(color: t.textFaint)),
              const SizedBox(width: TickityThemeTokens.s2),
              const TKbd('⌘K'),
              const SizedBox(width: TickityThemeTokens.s3),
              Text('· every shortcut with', style: t.small.copyWith(color: t.textFaint)),
              const SizedBox(width: TickityThemeTokens.s2),
              const TKbd('?'),
            ],
          ),
        ),
      ],
    );
  }
}

/// Team → Project → Issue: three tiles on a path that fills as each is made.
class _Journey extends StatelessWidget {
  const _Journey({required this.done, required this.current, required this.pulse});
  final List<bool> done;
  final int current;
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final filled = done.where((d) => d).length;
    return SizedBox(
      key: const ValueKey('welcome-journey'),
      height: 150,
      child: TweenAnimationBuilder<double>(
        // How much of the path is lit: to the current tile.
        tween: Tween(end: (filled.clamp(0, 2)) / 2),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeInOutCubic,
        builder: (context, progress, _) => AnimatedBuilder(
          animation: pulse,
          builder: (context, _) => CustomPaint(
            painter: _JourneyPainter(t, done: done, current: current, progress: progress, pulse: pulse.value),
          ),
        ),
      ),
    );
  }
}

enum _Glyph { team, project, issue }

class _JourneyPainter extends CustomPainter {
  _JourneyPainter(this.t, {required this.done, required this.current, required this.progress, required this.pulse});
  final TickityThemeTokens t;
  final List<bool> done;
  final int current;
  final double progress, pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final gap = math.min(220.0, size.width / 3.4);
    final xs = [size.width / 2 - gap, size.width / 2, size.width / 2 + gap];
    final accent = t.accent, teal = hueShift(accent, 34);

    // The path: dashed where it's still ahead, a gradient where it's lit.
    final start = Offset(xs[0], cy), end = Offset(xs[2], cy);
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(xs[0] + gap * .5, cy - 34, xs[1] - gap * .5, cy + 34, xs[1], cy)
      ..cubicTo(xs[1] + gap * .5, cy - 34, xs[2] - gap * .5, cy + 34, end.dx, end.dy);
    final metric = path.computeMetrics().first;
    final dash = Paint()
      ..color = t.textFaint.withValues(alpha: .45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var d = 0.0; d < metric.length; d += 10) {
      canvas.drawPath(metric.extractPath(d, d + 4), dash);
    }
    if (progress > 0) {
      canvas.drawPath(
        metric.extractPath(0, metric.length * progress),
        Paint()
          ..shader = LinearGradient(colors: [accent, teal]).createShader(Rect.fromPoints(start, end))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round,
      );
      // A spark travelling at the lit end.
      final tip = metric.getTangentForOffset(metric.length * progress)?.position;
      if (tip != null && progress < 1) {
        canvas.drawCircle(
          tip,
          9,
          Paint()
            ..shader = RadialGradient(colors: [teal.withValues(alpha: .7), teal.withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: tip, radius: 9)),
        );
      }
    }

    // The tiles.
    for (final (k, x) in xs.indexed) {
      final c = Offset(x, cy);
      final isDone = done[k], isCurrent = k == current;
      final wave = math.sin(pulse * 2 * math.pi);
      final side = 64.0 + (isCurrent ? 4 * wave.abs() : 0);
      if (isCurrent) {
        // A ring breathing out from the next step.
        final r = 42 + 14 * pulse;
        canvas.drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            // Fades in as well as out, so the ring never pops back when the loop restarts.
            ..color = accent.withValues(alpha: .45 * math.sin(pulse * math.pi)),
        );
        canvas.drawCircle(
          c,
          56,
          Paint()
            ..shader = RadialGradient(colors: [accent.withValues(alpha: .3), accent.withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: c, radius: 56)),
        );
      }
      final tile = RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: side, height: side),
        const Radius.circular(20),
      );
      canvas.drawRRect(
        tile.shift(const Offset(0, 6)),
        Paint()
          ..color = (isDone || isCurrent ? accent : const Color(0xFF000000)).withValues(alpha: .25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
      canvas.drawRRect(
        tile,
        isDone || isCurrent
            ? (Paint()
                ..shader = LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(accent, const Color(0xFFFFFFFF), .18)!, isDone ? teal : accent],
                ).createShader(tile.outerRect))
            : (Paint()..color = t.raised),
      );
      canvas.drawRRect(
        tile.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = isDone || isCurrent ? const Color(0x40FFFFFF) : t.border,
      );
      _glyph(canvas, c, _Glyph.values[k], isDone || isCurrent ? const Color(0xFFFFFFFF) : t.textFaint);
      if (isDone) {
        // A check badge on the corner.
        final b = c + Offset(side / 2 - 4, -side / 2 + 4);
        canvas.drawCircle(b, 11, Paint()..color = t.bg);
        canvas.drawCircle(b, 9, Paint()..color = t.success);
        canvas.drawPath(
          Path()
            ..moveTo(b.dx - 4, b.dy)
            ..lineTo(b.dx - 1, b.dy + 3)
            ..lineTo(b.dx + 4.5, b.dy - 3),
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  }

  void _glyph(Canvas canvas, Offset c, _Glyph g, Color color) {
    final s = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (g) {
      case _Glyph.team:
        // Two people.
        canvas
          ..drawCircle(c + const Offset(-6, -6), 5, s)
          ..drawCircle(c + const Offset(8, -4), 4, s)
          ..drawArc(
            Rect.fromCenter(center: c + const Offset(-6, 12), width: 22, height: 18),
            math.pi,
            math.pi,
            false,
            s,
          )
          ..drawArc(
            Rect.fromCenter(center: c + const Offset(9, 11), width: 14, height: 13),
            math.pi * 1.1,
            math.pi * .8,
            false,
            s,
          );
      case _Glyph.project:
        // Stacked layers.
        canvas
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - 13, c.dy - 13, 18, 18), const Radius.circular(4)), s)
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx - 4, c.dy - 4, 18, 18), const Radius.circular(4)), s);
      case _Glyph.issue:
        // A status ring, half filled.
        canvas
          ..drawCircle(c, 12, s)
          ..drawPath(
            Path()
              ..moveTo(c.dx, c.dy - 7)
              ..arcTo(Rect.fromCircle(center: c, radius: 7), -math.pi / 2, math.pi, false)
              ..close(),
            Paint()..color = color,
          );
    }
  }

  @override
  bool shouldRepaint(_JourneyPainter old) =>
      old.t != t ||
      old.progress != progress ||
      old.pulse != pulse ||
      old.current != current ||
      old.done.join() != done.join();
}

/// One step: its number (a check when done), what it is, and its button.
class _Step extends StatelessWidget {
  const _Step({
    super.key,
    required this.number,
    required this.title,
    required this.line,
    required this.done,
    required this.current,
    this.action,
  });
  final int number;
  final String title, line;
  final bool done, current;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s5, vertical: TickityThemeTokens.s4),
      decoration: BoxDecoration(
        color: current ? t.accent.withValues(alpha: .07) : t.raised.withValues(alpha: done ? .5 : 1),
        border: Border.all(color: current ? t.accent.withValues(alpha: .5) : t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg + 2),
        boxShadow: current
            ? [BoxShadow(color: t.accent.withValues(alpha: .14), blurRadius: 24, offset: const Offset(0, 8))]
            : null,
      ),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 360),
            transitionBuilder: (child, a) => ScaleTransition(
              scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
              child: FadeTransition(opacity: a, child: child),
            ),
            child: Container(
              key: ValueKey(done),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: done ? t.success : (current ? t.accent : t.hover),
                shape: BoxShape.circle,
              ),
              child: done
                  ? const Text(
                      '✓',
                      style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 14, fontWeight: FontWeight.w700),
                    )
                  : Text(
                      '$number',
                      style: t.small.copyWith(
                        fontWeight: FontWeight.w700,
                        color: current ? const Color(0xFFFFFFFF) : t.textDim,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: TickityThemeTokens.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: t.heading.copyWith(
                    color: done ? t.textDim : t.text,
                    decoration: done ? TextDecoration.lineThrough : null,
                    decorationColor: t.textFaint,
                  ),
                ),
                const SizedBox(height: TickityThemeTokens.s1),
                Text(line, style: t.dim, maxLines: 2),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: TickityThemeTokens.s4), action!],
          if (done)
            Text(
              'Done',
              style: t.small.copyWith(color: t.success, fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}
