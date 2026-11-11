import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// A flat SVG, as logos are exported: `<path d fill>` elements, optionally inside `<g clip-path>` groups clipped by
/// a `<rect>`. No strokes, gradients, text or transforms on paths: enough to draw a logo without an SVG package.
class FlatSvg {
  /// Creates the drawing.
  const FlatSvg(this.shapes);

  /// The filled paths in paint order, each with its clip (if any).
  final List<({Path path, Color color, Rect? clip})> shapes;

  /// What is actually drawn (the viewBox often has room around it), so the drawing can be aligned by its ink.
  Rect get bounds {
    Rect? out;
    for (final s in shapes) {
      var b = s.path.getBounds();
      if (s.clip != null) b = b.intersect(s.clip!);
      out = out == null ? b : out.expandToInclude(b);
    }
    return out ?? Rect.zero;
  }
}

final _tag = RegExp(r'<(/?)([A-Za-z][\w:-]*)([^>]*?)(/?)>');

String? _attr(String attrs, String name) => RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(attrs)?.group(1);

double _num(String? s) => double.tryParse(s ?? '') ?? 0;

/// `#RGB`, `#RRGGBB` or `#RRGGBBAA`; black otherwise (SVG's default fill).
Color _color(String? hex) {
  var h = (hex ?? '').trim();
  if (!h.startsWith('#')) return const Color(0xFF000000);
  h = h.substring(1);
  if (h.length == 3) h = [for (final c in h.split('')) '$c$c'].join();
  if (h.length == 6) h = '${h}FF';
  final v = int.tryParse(h, radix: 16);
  if (h.length != 8 || v == null) return const Color(0xFF000000);
  return Color(((v & 0xFF) << 24) | (v >> 8));
}

/// Parses [svg] (see [FlatSvg]).
FlatSvg parseFlatSvg(String svg) {
  // The clip rects, by id.
  final clips = <String, Rect>{};
  String? clipId;
  for (final m in _tag.allMatches(svg)) {
    final closing = m[1] == '/', name = m[2]!, attrs = m[3]!;
    if (name == 'clipPath') clipId = closing ? null : _attr(attrs, 'id');
    if (name == 'rect' && clipId != null) {
      var x = _num(_attr(attrs, 'x')), y = _num(_attr(attrs, 'y'));
      final t = RegExp(r'translate\(\s*([-\d.eE]+)[\s,]+([-\d.eE]+)\s*\)').firstMatch(_attr(attrs, 'transform') ?? '');
      if (t != null) {
        x += _num(t[1]);
        y += _num(t[2]);
      }
      clips[clipId] = Rect.fromLTWH(x, y, _num(_attr(attrs, 'width')), _num(_attr(attrs, 'height')));
    }
  }
  final shapes = <({Path path, Color color, Rect? clip})>[];
  final groups = <Rect?>[];
  var hidden = 0; // inside <defs> or <clipPath>: not drawn
  for (final m in _tag.allMatches(svg)) {
    final closing = m[1] == '/', name = m[2]!, attrs = m[3]!, empty = m[4] == '/';
    switch (name) {
      case 'defs' || 'clipPath':
        if (empty) break;
        hidden += closing ? -1 : 1;
      case 'g':
        if (closing) {
          if (groups.isNotEmpty) groups.removeLast();
        } else if (!empty) {
          final ref = RegExp(r'url\(#([^)]+)\)').firstMatch(_attr(attrs, 'clip-path') ?? '');
          groups.add(ref == null ? (groups.isEmpty ? null : groups.last) : clips[ref[1]]);
        }
      case 'path' when hidden == 0 && !closing:
        final d = _attr(attrs, 'd');
        final fill = _attr(attrs, 'fill');
        if (d == null || fill == 'none') break;
        Rect? clip;
        for (final g in groups) {
          if (g != null) clip = clip == null ? g : clip.intersect(g);
        }
        shapes.add((path: parseSvgPath(d), color: _color(fill), clip: clip));
    }
  }
  return FlatSvg(shapes);
}

final _pathToken = RegExp(r'[MmLlHhVvCcSsQqTtZz]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

/// The [Path] of SVG path data [d]: moves, lines, cubic and quadratic curves (with their smooth forms), closes;
/// absolute and relative. Arcs are not supported (a flat logo export has none).
Path parseSvgPath(String d) {
  final tokens = [for (final m in _pathToken.allMatches(d)) m[0]!];
  final path = Path();
  var k = 0;
  var cmd = '';
  var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0;
  // The last control point, for S and T.
  double? cx, cy;
  var lastCurve = '';
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double next() => double.parse(tokens[k++]);
  while (k < tokens.length) {
    if (isCmd(tokens[k])) {
      cmd = tokens[k++];
    } else if (cmd.isEmpty) {
      k++;
      continue;
    }
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + next();
        y = oy + next();
        path.moveTo(x, y);
        startX = x;
        startY = y;
        // Further pairs are lines.
        cmd = rel ? 'l' : 'L';
        lastCurve = '';
      case 'L':
        x = ox + next();
        y = oy + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'H':
        x = ox + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'V':
        y = oy + next();
        path.lineTo(x, y);
        lastCurve = '';
      case 'C':
        final x1 = ox + next(), y1 = oy + next(), x2 = ox + next(), y2 = oy + next();
        x = ox + next();
        y = oy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        (cx, cy, lastCurve) = (x2, y2, 'C');
      case 'S':
        final x1 = lastCurve == 'C' ? 2 * x - cx! : x, y1 = lastCurve == 'C' ? 2 * y - cy! : y;
        final x2 = ox + next(), y2 = oy + next();
        x = ox + next();
        y = oy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        (cx, cy, lastCurve) = (x2, y2, 'C');
      case 'Q':
        final x1 = ox + next(), y1 = oy + next();
        x = ox + next();
        y = oy + next();
        path.quadraticBezierTo(x1, y1, x, y);
        (cx, cy, lastCurve) = (x1, y1, 'Q');
      case 'T':
        final x1 = lastCurve == 'Q' ? 2 * x - cx! : x, y1 = lastCurve == 'Q' ? 2 * y - cy! : y;
        x = ox + next();
        y = oy + next();
        path.quadraticBezierTo(x1, y1, x, y);
        (cx, cy, lastCurve) = (x1, y1, 'Q');
      case 'Z':
        path.close();
        x = startX;
        y = startY;
        lastCurve = '';
        // Z takes no numbers: a number after it would loop forever.
        cmd = '';
      default:
        // An unsupported command (an arc): skip its numbers.
        while (k < tokens.length && !isCmd(tokens[k])) {
          k++;
        }
    }
  }
  return path;
}

/// Parsed drawings by asset (the result, not a future: a future belongs to the zone that made it).
final _cache = <String, FlatSvg>{};

/// A flat SVG asset drawn at [height], aligned by its ink (not its viewBox), in its own colours or all in [color].
class FlatSvgImage extends StatefulWidget {
  /// Creates the image.
  const FlatSvgImage(this.asset, {super.key, required this.height, this.color, this.bundle});

  /// The asset path, e.g. `assets/logo.svg`.
  final String asset;

  /// The drawn height; the width follows.
  final double height;

  /// Every shape in this colour, when given.
  final Color? color;

  /// Where the asset comes from ([rootBundle] when null).
  final AssetBundle? bundle;

  @override
  State<FlatSvgImage> createState() => _FlatSvgImageState();
}

class _FlatSvgImageState extends State<FlatSvgImage> {
  late FlatSvg? _svg = _cache[widget.asset];

  @override
  void initState() {
    super.initState();
    if (_svg == null) {
      (widget.bundle ?? rootBundle).loadString(widget.asset).then((text) {
        final svg = _cache[widget.asset] = parseFlatSvg(text);
        if (mounted) setState(() => _svg = svg);
      }, onError: (Object _) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _svg, h = widget.height;
    final b = s?.bounds;
    if (s == null || b == null || b.isEmpty) return SizedBox(height: h);
    return SizedBox(
      width: h * b.width / b.height,
      height: h,
      child: CustomPaint(painter: _FlatSvgPainter(s, b, widget.color)),
    );
  }
}

class _FlatSvgPainter extends CustomPainter {
  _FlatSvgPainter(this.svg, this.bounds, this.color);
  final FlatSvg svg;
  final Rect bounds;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / bounds.height;
    canvas
      ..save()
      ..scale(scale)
      ..translate(-bounds.left, -bounds.top);
    for (final s in svg.shapes) {
      canvas.save();
      if (s.clip != null) canvas.clipRect(s.clip!);
      canvas.drawPath(s.path, Paint()..color = color ?? s.color);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlatSvgPainter old) => old.svg != svg || old.color != color;
}
