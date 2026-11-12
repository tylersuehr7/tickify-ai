// Renders the app icon (macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png), then `tool/app-icon`
// resizes it. Run with `flutter test tool/app_icon_test.dart` (it is a tool, not part of the suite).
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The icon at [s] pixels: the macOS grid (a 824-pixel body, inset 100, in 1024), a violet-to-ink gradient, and a
/// white ticket, tilted, with a gradient check above its perforation and two lines of text below it.
void paintIcon(Canvas canvas, double s) {
  final k = s / 1024;
  canvas.scale(k);
  const body = Rect.fromLTWH(100, 100, 824, 824);
  final shape = RRect.fromRectAndRadius(body, const Radius.circular(186));

  // The body's shadow, then the body.
  canvas.drawRRect(
    shape.shift(const Offset(0, 12)),
    Paint()
      ..color = const Color(0x55000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
  );
  canvas.drawRRect(
    shape,
    Paint()
      ..shader = ui.Gradient.linear(
        body.topLeft,
        body.bottomRight,
        const [Color(0xFF8E7DFF), Color(0xFF5B48E8), Color(0xFF2A1F78)],
        const [0, .48, 1],
      ),
  );
  // A soft light from the top, and a faint inner rim.
  canvas.save();
  canvas.clipRRect(shape);
  canvas.drawCircle(
    const Offset(380, 160),
    620,
    Paint()..shader = ui.Gradient.radial(const Offset(380, 160), 620, const [Color(0x40FFFFFF), Color(0x00FFFFFF)]),
  );
  canvas.restore();
  canvas.drawRRect(
    shape.deflate(2),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const Color(0x26FFFFFF),
  );

  // The ticket.
  canvas.save();
  canvas.translate(512, 520);
  canvas.rotate(-8 * math.pi / 180);
  const w = 470.0, h = 560.0, notchY = 70.0, notch = 46.0;
  final card = Path()
    ..addRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(64)),
    );
  final notches = Path()
    ..addOval(Rect.fromCircle(center: const Offset(-w / 2, notchY), radius: notch))
    ..addOval(Rect.fromCircle(center: const Offset(w / 2, notchY), radius: notch));
  final ticket = Path.combine(PathOperation.difference, card, notches);
  canvas.drawPath(
    ticket.shift(const Offset(0, 22)),
    Paint()
      ..color = const Color(0x66140C4A)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
  );
  canvas.drawPath(
    ticket,
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, -h / 2), const Offset(0, h / 2), const [
        Color(0xFFFFFFFF),
        Color(0xFFEDEBFF),
      ]),
  );
  // The perforation.
  final perf = Paint()
    ..color = const Color(0xFFC9C3F5)
    ..strokeWidth = 9
    ..strokeCap = StrokeCap.round;
  for (var x = -w / 2 + notch + 28; x < w / 2 - notch - 14; x += 34) {
    canvas.drawLine(Offset(x, notchY), Offset(x + 12, notchY), perf);
  }
  // The check, above it.
  final check = Path()
    ..moveTo(-108, -90)
    ..lineTo(-30, -14)
    ..lineTo(120, -168);
  canvas.drawPath(
    check,
    Paint()
      ..shader = ui.Gradient.linear(const Offset(-120, -170), const Offset(130, -10), const [
        Color(0xFF7B68FF),
        Color(0xFF3B2DB8),
      ])
      ..style = PaintingStyle.stroke
      ..strokeWidth = 62
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  // Two lines of text, below it.
  final text = Paint()..color = const Color(0xFFCFC9F7);
  canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-150, 140, 300, 30), const Radius.circular(15)), text);
  canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-150, 194, 196, 30), const Radius.circular(15)), text);
  canvas.restore();
}

void main() {
  testWidgets('render the app icon', (tester) async {
    await tester.runAsync(() async {
      const size = 1024.0;
      final recorder = ui.PictureRecorder();
      paintIcon(Canvas(recorder), size);
      final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
