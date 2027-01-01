/// The status and priority marks.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// A status glyph: a disc with opposing arrows (Triage), dashed ring (Backlog), ring (Todo), half (In Progress),
/// three-quarters (In Review), filled with a
/// check (Done), ring with a cross (Canceled); a pod's own statuses get an accent ring with a dot.
class StatusIcon extends StatelessWidget {
  /// Creates the icon.
  const StatusIcon(this.status, {super.key, this.size = 14});

  /// The status name.
  final String status;

  /// Diameter.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = statusColor(t, status);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _StatusPainter(status, color, t.bg)),
    );
  }
}

/// The color of [status]'s glyph (a pod's own statuses: the accent).
Color statusColor(ThemeTokens t, String status) => switch (status) {
  'Triage' => Color.lerp(t.warning, t.danger, .45)!,
  'Backlog' => t.textFaint,
  'Todo' => t.textDim,
  'In Progress' => t.warning,
  'In Review' => t.info,
  'Done' || 'Live' => t.success,
  'Canceled' => t.textFaint,
  _ => t.accent, // a pod's own status (Settings adds them): a ring with a dot
};

class _StatusPainter extends CustomPainter {
  _StatusPainter(this.status, this.color, this.bg);
  final String status;
  final Color color, bg;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 1;
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final fill = Paint()..color = color;
    switch (status) {
      case 'Triage':
        // Linear's triage mark: a filled disc with two opposing arrows.
        canvas.drawCircle(c, r + .5, fill);
        final arrow = Paint()
          ..color = bg
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * .09
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final w = size.width, head = w * .13;
        final top = w * .38, bottom = w * .62, left = w * .28, right = w * .72;
        canvas.drawLine(Offset(left, top), Offset(right, top), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(right - head, top - head)
            ..lineTo(right, top)
            ..lineTo(right - head, top + head),
          arrow,
        );
        canvas.drawLine(Offset(right, bottom), Offset(left, bottom), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(left + head, bottom - head)
            ..lineTo(left, bottom)
            ..lineTo(left + head, bottom + head),
          arrow,
        );
      case 'Backlog':
        for (var k = 0; k < 8; k++) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: r), k * math.pi / 4, math.pi / 8, false, ring);
        }
      case 'In Progress' || 'In Review':
        canvas.drawCircle(c, r, ring);
        final sweep = status == 'In Progress' ? math.pi : 1.5 * math.pi;
        canvas.drawArc(Rect.fromCircle(center: c, radius: r - 2.5), -math.pi / 2, sweep, true, fill);
      case 'Live':
        // Shipped and running: a ring around a dot.
        canvas.drawCircle(c, r, ring);
        canvas.drawCircle(c, r * .45, fill);
      case 'Done':
        canvas.drawCircle(c, r, fill);
        final check = Paint()
          ..color = bg
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        final path = Path()
          ..moveTo(c.dx - r * 0.45, c.dy)
          ..lineTo(c.dx - r * 0.1, c.dy + r * 0.35)
          ..lineTo(c.dx + r * 0.45, c.dy - r * 0.35);
        canvas.drawPath(path, check);
      case 'Canceled':
        canvas.drawCircle(c, r, ring);
        canvas.drawLine(c.translate(-r * 0.45, -r * 0.45), c.translate(r * 0.45, r * 0.45), ring);
        canvas.drawLine(c.translate(r * 0.45, -r * 0.45), c.translate(-r * 0.45, r * 0.45), ring);
      case 'Todo':
        canvas.drawCircle(c, r, ring);
      default:
        canvas.drawCircle(c, r, ring);
        canvas.drawCircle(c, 1.5, fill);
    }
  }

  @override
  bool shouldRepaint(_StatusPainter old) => old.status != status || old.color != color || old.bg != bg;
}

/// A priority glyph: three bars filled by level (High 3, Medium 2, Low 1), a filled square with `!` for Urgent, a
/// dash for None.
class PriorityIcon extends StatelessWidget {
  /// Creates the icon.
  const PriorityIcon(this.priority, {super.key, this.size = 14});

  /// 0–4.
  final int priority;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _PriorityPainter(priority, t)),
    );
  }
}

class _PriorityPainter extends CustomPainter {
  _PriorityPainter(this.priority, this.t);
  final int priority;
  final ThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (priority == 1) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
        Paint()..color = t.danger,
      );
      final p = Paint()..color = t.bg;
      canvas.drawRect(Rect.fromLTWH(w / 2 - 1, w * 0.2, 2, w * 0.4), p);
      canvas.drawRect(Rect.fromLTWH(w / 2 - 1, w * 0.7, 2, 2), p);
      return;
    }
    if (priority <= 0 || priority > 4) {
      canvas.drawRect(Rect.fromLTWH(w * 0.2, w / 2 - 0.75, w * 0.6, 1.5), Paint()..color = t.textFaint);
      return;
    }
    final filled = 5 - priority; // High 3, Medium 2, Low 1
    for (var k = 0; k < 3; k++) {
      final h = w * (0.35 + 0.25 * k);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(w * (0.1 + 0.3 * k), w - h, w * 0.22, h), const Radius.circular(1)),
        Paint()..color = k < filled ? t.textDim : t.border,
      );
    }
  }

  @override
  bool shouldRepaint(_PriorityPainter old) => old.priority != priority || old.t != t;
}
