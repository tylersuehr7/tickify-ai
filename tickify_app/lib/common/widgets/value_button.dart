/// A value shown as a quiet button that opens a picker.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../widgets.dart';

/// A small button-like value in a page header: [label] with a chevron, hover-highlighted. Opens a picker.
class ValueButton extends StatefulWidget {
  /// Creates the button.
  const ValueButton({
    super.key,
    required this.label,
    required this.onTap,
    this.leading,
    this.faint = false,
    this.color,
  });

  /// The label's color, when it says something (a late date in the warning color); the usual dim text when null.
  final Color? color;

  /// The current value (or a prompt to set one).
  final String label;

  /// Opens the picker; null makes it plain text.
  final VoidCallback? onTap;

  /// A glyph before the label.
  final Widget? leading;

  /// Dim: nothing is set yet.
  final bool faint;

  @override
  State<ValueButton> createState() => _ValueButtonState();
}

class _ValueButtonState extends State<ValueButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: enabled && _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.leading != null) ...[widget.leading!, const SizedBox(width: ThemeTokens.s3)],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(color: widget.color ?? (widget.faint ? t.textFaint : t.textDim)),
                ),
              ),
              if (enabled && _hover) ...[const SizedBox(width: ThemeTokens.s2), TChevronDown(color: t.textFaint)],
            ],
          ),
        ),
      ),
    );
  }
}
