/// A workspace's mark: the first letter of its name on a soft accent tile.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// The first letter of [name] on a rounded accent tile, [size] wide.
class WorkspaceMark extends StatelessWidget {
  /// Creates the mark.
  const WorkspaceMark(this.name, {super.key, this.size = 22});

  /// The workspace's name.
  final String name;

  /// Its width and height.
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(size * 3 / 11), // 6 at the usual 22
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: t.small.copyWith(color: t.accent, fontWeight: FontWeight.w700, fontSize: size / 2),
      ),
    );
  }
}
