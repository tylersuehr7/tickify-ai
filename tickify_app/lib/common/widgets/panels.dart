/// Surfaces: a panel, a hairline, an empty state, a progress bar.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// A bordered surface.
class TPanel extends StatelessWidget {
  /// Creates a panel.
  const TPanel({super.key, required this.child, this.padding = const EdgeInsets.all(ThemeTokens.s4)});

  /// Contents.
  final Widget child;

  /// Inner padding.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radiusLg + 2),
      ),
      child: child,
    );
  }
}

/// A hairline.
class TDivider extends StatelessWidget {
  /// Creates a divider; [vertical] for a vertical line.
  const TDivider({super.key, this.vertical = false});

  /// Orientation.
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final c = TickifyTheme.of(context).border;
    return vertical ? Container(width: 1, color: c) : Container(height: 1, color: c);
  }
}

/// A thin progress bar.
class TProgress extends StatelessWidget {
  /// Creates the bar; [value] is 0–1.
  const TProgress(this.value, {super.key, this.width = 72});

  /// Fraction done.
  final double value;

  /// Bar width.
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: width,
      height: 4,
      decoration: BoxDecoration(color: t.border, borderRadius: BorderRadius.circular(2)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: value.clamp(0, 1).toDouble(),
        heightFactor: 1, // an empty box is no taller than it must be: without this the fill is 0 high
        child: DecoratedBox(
          decoration: BoxDecoration(color: t.success, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }
}
