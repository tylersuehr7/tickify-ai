/// The guitar finishes: criss-crossed tape stripes over a base coat, after three famous late-'70s guitars.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'finishes.dart';

const _ink = Color(0xFF121216), _bone = Color(0xFFF2F1EC);

/// A guitar's look: its [base] coat, then each of [layers] as a coat of criss-crossed stripes, in order.
final class GuitarFinish extends Finish {
  /// Creates a finish.
  const GuitarFinish(
    this.id,
    this.name, {
    required this.base,
    required this.layers,
    required this.tint,
    required this.accentDark,
    required this.accentLight,
    required this.seed,
  });

  @override
  final String id;

  @override
  final String name;

  /// The body's color.
  final Color base;

  /// The stripes' colors, a coat each, the last on top.
  final List<Color> layers;

  @override
  final Color tint;

  /// The accent on the dark appearance.
  final Color accentDark;

  /// The accent on the light appearance.
  final Color accentLight;

  /// Where its stripes fall: the same every time.
  final int seed;

  @override
  Color accentOn(Brightness brightness) => brightness == Brightness.dark ? accentDark : accentLight;

  @override
  CustomPainter frame({required bool dark}) => GuitarFrameStripesPainter(this, dark: dark);

  @override
  CustomPainter swatch() => GuitarStripesPainter(this, unit: 40);
}

/// The guitar finishes, in order of year.
const guitarFinishes = [
  GuitarFinish(
    'eruption',
    "'78 Eruption",
    base: _bone,
    layers: [_ink],
    tint: Color(0xFF808080),
    accentDark: Color(0xFFE4E3DE),
    accentLight: Color(0xFF2A2A31),
    seed: 78,
  ),
  GuitarFinish(
    'bumblebee',
    "'79 Bumblebee",
    base: _ink,
    layers: [Color(0xFFF5C02A)],
    tint: Color(0xFFB0912F),
    accentDark: Color(0xFFF5C33B),
    accentLight: Color(0xFF9A7200),
    seed: 79,
  ),
  GuitarFinish(
    'diver',
    "'80 Diver",
    base: Color(0xFFD42A30),
    layers: [_ink, _bone],
    tint: Color(0xFFB0403C),
    accentDark: Color(0xFFFF5C61),
    accentLight: Color(0xFFC21F2A),
    seed: 80,
  ),
];

/// Paints [finish] over [area] at [alpha]: the base coat, then each layer's stripes, criss-crossing at every angle,
/// half bold and half thin, as tape laid by hand. [unit] sets their scale (a bold stripe is about a tenth of it);
/// the same [finish] and [area] always fall the same way.
///
/// The guitar is painted opaque and faded as one piece, so tape over tape looks like tape (crossings never darken),
/// and the base coat shows through as a wash with the tape on it.
void paintGuitarStripes(Canvas canvas, Rect area, GuitarFinish finish, {double unit = 120, double alpha = 1}) {
  canvas.save();
  canvas.clipRect(area);
  if (alpha < 1) canvas.saveLayer(area, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
  canvas.drawRect(area, Paint()..color = finish.base);
  final reach = area.longestSide + unit; // every stripe runs right across
  for (final (k, color) in finish.layers.indexed) {
    final random = math.Random(finish.seed * 31 + k);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    // About one stripe for each third of a unit of the area's edges: as on the guitars, about half the body taped.
    // With more than one coat each is sparer, so the base still leads (red, on '80 Diver).
    final perCoat = 1 / math.sqrt(finish.layers.length);
    final count = math.max(5, ((area.width + area.height) / (unit * .3) * perCoat).round());
    for (var i = 0; i < count; i++) {
      final roll = random.nextDouble();
      // Mostly diagonals, some near upright, a few near flat.
      final degrees = roll < .6
          ? (25 + random.nextDouble() * 40) * (random.nextBool() ? 1 : -1)
          : roll < .85
          ? 78 + random.nextDouble() * 24
          : -14 + random.nextDouble() * 28;
      final angle = degrees * math.pi / 180;
      // Half of them bold, half thin pinstripes.
      paint.strokeWidth =
          unit * (random.nextDouble() < .5 ? .08 + random.nextDouble() * .06 : .02 + random.nextDouble() * .025);
      final through = Offset(
        area.left + random.nextDouble() * area.width,
        area.top + random.nextDouble() * area.height,
      );
      final along = Offset(math.cos(angle), -math.sin(angle)) * reach;
      canvas.drawLine(through - along, through + along, paint);
    }
  }
  if (alpha < 1) canvas.restore();
  canvas.restore();
}

/// A finish's stripes filling the whole canvas (its swatch in Settings).
class GuitarStripesPainter extends CustomPainter {
  /// Paints [finish] at [unit] scale.
  GuitarStripesPainter(this.finish, {this.unit = 120});

  /// The finish.
  final GuitarFinish finish;

  /// The stripes' scale.
  final double unit;

  @override
  void paint(Canvas canvas, Size size) => paintGuitarStripes(canvas, Offset.zero & size, finish, unit: unit);

  @override
  bool shouldRepaint(GuitarStripesPainter old) => old.finish != finish || old.unit != unit;
}

/// A finish on the window frame, subtly: a thin band of its stripes along the window's top edge, and a whisper of
/// them fading in at the bottom left, behind the foot of the sidebar.
class GuitarFrameStripesPainter extends CustomPainter {
  /// Paints [finish] on the frame, quieter on light ([dark] false).
  GuitarFrameStripesPainter(this.finish, {required this.dark});

  /// The finish.
  final GuitarFinish finish;

  /// Whether the frame is dark.
  final bool dark;

  /// The top band's height.
  static const band = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    paintGuitarStripes(canvas, Rect.fromLTWH(0, 0, size.width, band), finish, unit: 90, alpha: dark ? .95 : .9);
    // A square from the bottom left, faded to nothing at its top and right edges (no line where it stops).
    final side = math.min(300.0, size.width);
    final corner = Rect.fromLTWH(0, size.height - side, side, side);
    canvas.saveLayer(corner, Paint());
    // Light frames need a little more to read than dark ones.
    paintGuitarStripes(canvas, corner, finish, unit: 160, alpha: dark ? .12 : .2);
    canvas.drawRect(
      corner,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = const RadialGradient(
          center: Alignment.bottomLeft,
          radius: 1,
          colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        ).createShader(corner),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(GuitarFrameStripesPainter old) => old.finish != finish || old.dark != dark;
}
