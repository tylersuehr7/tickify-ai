/// Text: the token styles, and a keycap.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Text in one of the token styles.
class TText extends StatelessWidget {
  /// Creates text.
  const TText(this.text, {super.key, this.kind = TextKind.body, this.color, this.maxLines = 1});

  /// The text.
  final String text;

  /// Which style.
  final TextKind kind;

  /// Override color.
  final Color? color;

  /// Lines before ellipsis.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = switch (kind) {
      TextKind.body => t.body,
      TextKind.dim => t.dim,
      TextKind.small => t.small,
      TextKind.heading => t.heading,
      TextKind.title => t.title,
      TextKind.mono => t.mono,
    };
    return Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: color == null ? style : style.copyWith(color: color),
    );
  }
}

/// Token text styles.
enum TextKind {
  /// Body.
  body,

  /// Secondary.
  dim,

  /// Small.
  small,

  /// Section heading.
  heading,

  /// Page title.
  title,

  /// Monospace (IDs).
  mono,
}

/// A keycap: a keyboard shortcut shown as a small rounded key (`⌘K`, `C`).
class TKbd extends StatelessWidget {
  /// Creates a keycap.
  const TKbd(this.label, {super.key});

  /// The key(s).
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    // No `alignment` here: an aligned Container grows to fill its parent, and a keycap in a fixed-height row (the
    // search pill) would become as tall as the row.
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: t.hover,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: t.small.copyWith(fontSize: 10.5, height: 1.3, color: t.textDim, fontWeight: FontWeight.w500),
      ),
    );
  }
}
