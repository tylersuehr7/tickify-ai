/// The shared look of the authoring dialogs: a dimmed window, a card near the top, Esc closes, Cmd+Enter submits.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../picker.dart';
import '../theme.dart';
import '../widgets.dart';

/// The shared look of the authoring dialogs: a dimmed window, a card near the top, Esc closes, ⌘↵ submits.
class DialogFrame extends StatelessWidget {
  /// Creates the frame.
  const DialogFrame({
    super.key,
    required this.title,
    required this.child,
    required this.onClose,
    this.onSubmit,
    this.width = 520,
    this.picker,
  });

  /// The small heading.
  final String title;

  /// The body.
  final Widget child;

  /// Closes it.
  final VoidCallback onClose;

  /// ⌘↵.
  final VoidCallback? onSubmit;

  /// Card width.
  final double width;

  /// A picker open over the dialog.
  final PickerSpec? picker;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: onClose,
            child: ColoredBox(color: t.bg.withValues(alpha: .6)),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.5),
          child: Focus(
            onKeyEvent: (node, e) {
              if (e is! KeyDownEvent) return KeyEventResult.ignored;
              if (e.logicalKey == LogicalKeyboardKey.escape) {
                onClose();
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
                onSubmit?.call();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Container(
              width: width,
              padding: const EdgeInsets.all(ThemeTokens.s6 - 4),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(ThemeTokens.radiusCanvas),
                boxShadow: ThemeTokens.popoverShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: t.heading),
                  const SizedBox(height: ThemeTokens.s4),
                  child,
                ],
              ),
            ),
          ),
        ),
        ?picker == null
            ? null
            : Positioned.fill(
                child: Picker(key: ObjectKey(picker), spec: picker!, onClose: onClose),
              ),
      ],
    );
  }
}

/// A labelled field in a dialog.
class DialogField extends StatelessWidget {
  /// Creates the field.
  const DialogField({super.key, required this.label, required this.child, this.hint, this.error});

  /// What it is.
  final String label;

  /// The control.
  final Widget child;

  /// Help below it.
  final String? hint;

  /// A problem with it, shown instead of the hint.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.small.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: ThemeTokens.s2 + 1),
        child,
        if (error != null || hint != null) ...[
          const SizedBox(height: ThemeTokens.s2),
          Text(error ?? hint!, style: t.small.copyWith(color: error != null ? t.danger : t.textFaint)),
        ],
      ],
    );
  }
}

/// A chip that opens a picker: a label with a chevron.
class PickerChip extends StatelessWidget {
  /// Creates the chip.
  const PickerChip({super.key, required this.label, required this.onTap, this.enabled = true});

  /// The current value.
  final String label;

  /// Opens the picker.
  final VoidCallback onTap;

  /// Whether it can be tapped.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4 - 1, vertical: ThemeTokens.s2 + 1),
          decoration: BoxDecoration(
            color: t.raised,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: TText(label, color: enabled ? null : t.textFaint)),
              if (enabled) ...[const SizedBox(width: ThemeTokens.s3), TChevronDown(color: t.textFaint)],
            ],
          ),
        ),
      ),
    );
  }
}

/// The footer: an error, then Cancel and the primary action.
class DialogFooter extends StatelessWidget {
  /// Creates the footer.
  const DialogFooter({
    super.key,
    required this.error,
    required this.label,
    required this.busy,
    required this.onClose,
    required this.onSubmit,
  });

  /// What went wrong with the last try, if anything.
  final String? error;

  /// The primary action's text ("Create team").
  final String? label;

  /// Whether the action is running (the button is disabled).
  final bool busy;

  /// Cancel.
  final VoidCallback onClose;

  /// The primary action.
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[const SizedBox(height: ThemeTokens.s3), TText(error!, color: t.danger, maxLines: 3)],
        const SizedBox(height: ThemeTokens.s5),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TButton('Cancel', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
            const SizedBox(width: ThemeTokens.s2),
            TButton(label!, kind: ButtonKind.primary, shortcut: '↵', onPressed: busy ? null : onSubmit),
          ],
        ),
      ],
    );
  }
}
