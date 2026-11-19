/// A pod's mark: its initial on a small tile in the pod's own color, so pods tell apart at a glance.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// The hues pods are colored from, spread around the wheel and chosen to sit well beside the accents.
const _hues = [262.0, 212.0, 178.0, 146.0, 42.0, 22.0, 344.0, 300.0, 196.0, 88.0];

/// [key]'s color (a pod's key: always the same color for the same pod), tuned for [t]'s appearance.
Color podColor(ThemeTokens t, String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  final dark = t.brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, _hues[h % _hues.length], dark ? .62 : .58, dark ? .66 : .46).toColor();
}

/// [name]'s first letter on a rounded tile tinted [podKey]'s color, [size] wide.
class PodMark extends StatelessWidget {
  /// Creates the mark.
  const PodMark({super.key, required this.name, required this.podKey, this.size = 18});

  /// The pod's name (its first letter shows).
  final String name;

  /// The pod's key (its color).
  final String podKey;

  /// Its width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = podColor(t, podKey);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: t.brightness == Brightness.dark ? .2 : .16),
        border: Border.all(color: color.withValues(alpha: .28)),
        borderRadius: BorderRadius.circular(size * .3),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: t.small.copyWith(color: color, fontWeight: FontWeight.w700, fontSize: size * .55, height: 1),
      ),
    );
  }
}
