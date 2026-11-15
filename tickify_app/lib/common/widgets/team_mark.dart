/// A team's mark: its initial on a small tile in the team's own color, so teams tell apart at a glance.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// The hues teams are colored from, spread around the wheel and chosen to sit well beside the accents.
const _hues = [262.0, 212.0, 178.0, 146.0, 42.0, 22.0, 344.0, 300.0, 196.0, 88.0];

/// [key]'s color (a team's key: always the same color for the same team), tuned for [t]'s appearance.
Color teamColor(ThemeTokens t, String key) {
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  final dark = t.brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, _hues[h % _hues.length], dark ? .62 : .58, dark ? .66 : .46).toColor();
}

/// [name]'s first letter on a rounded tile tinted [teamKey]'s color, [size] wide.
class TeamMark extends StatelessWidget {
  /// Creates the mark.
  const TeamMark({super.key, required this.name, required this.teamKey, this.size = 18});

  /// The team's name (its first letter shows).
  final String name;

  /// The team's key (its color).
  final String teamKey;

  /// Its width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = teamColor(t, teamKey);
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
