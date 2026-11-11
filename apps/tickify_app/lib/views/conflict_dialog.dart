import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';

/// The conflict dialog (PRD FI-3): another writer changed the key I was changing. Shows both values; 1 or Keep mine
/// re-applies mine, 2, Esc or Keep theirs leaves theirs. Arrows move between the two, Enter picks.
class ConflictDialog extends StatefulWidget {
  /// Creates the dialog.
  const ConflictDialog({super.key, required this.pending, required this.onResolve});

  /// The conflict.
  final PendingConflict pending;

  /// Called with true for Keep mine, false for Keep theirs.
  final ValueChanged<bool> onResolve;

  @override
  State<ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<ConflictDialog> {
  final _focus = FocusNode(debugLabel: 'conflict');
  var _mine = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.handled; // modal: nothing reaches the shell
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.digit1) {
      widget.onResolve(true);
    } else if (k == LogicalKeyboardKey.digit2 || k == LogicalKeyboardKey.escape) {
      widget.onResolve(false);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      widget.onResolve(_mine);
    } else if ([
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.tab,
    ].contains(k)) {
      setState(() => _mine = !_mine);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final c = widget.pending.conflict;
    final file = c.path.split('/').last.replaceFirst(RegExp(r'\.md$'), '');
    Widget side(String label, Object? value, bool mine, String key) => Expanded(
      child: GestureDetector(
        key: ValueKey('conflict-$key'),
        onTap: () => widget.onResolve(mine),
        child: Container(
          padding: const EdgeInsets.all(TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: _mine == mine ? t.selected : t.raised,
            border: Border.all(color: _mine == mine ? t.accent : t.border),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TText(label, kind: TextKind.small),
              const SizedBox(height: TickityThemeTokens.s2),
              TText(showValue(value), kind: TextKind.heading, maxLines: 3),
            ],
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: t.bg.withValues(alpha: .6))),
        Center(
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _onKey,
            child: Container(
              key: const ValueKey('conflict'),
              width: 520,
              padding: const EdgeInsets.all(TickityThemeTokens.s5),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.warning),
                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TText('${c.key} changed while you were editing it', kind: TextKind.heading, maxLines: 2),
                  const SizedBox(height: TickityThemeTokens.s2),
                  TText(
                    '$file was changed by someone else (an agent, Obsidian or another app). Pick the value to keep; '
                    'their other changes stay either way.',
                    kind: TextKind.dim,
                    maxLines: 3,
                  ),
                  const SizedBox(height: TickityThemeTokens.s4),
                  Row(
                    children: [
                      side('Yours  (1)', c.mine, true, 'mine'),
                      const SizedBox(width: TickityThemeTokens.s3),
                      side('Theirs, in the file now  (2)', c.theirs, false, 'theirs'),
                    ],
                  ),
                  const SizedBox(height: TickityThemeTokens.s4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TButton(
                        'Keep theirs',
                        kind: ButtonKind.ghost,
                        shortcut: 'esc',
                        onPressed: () => widget.onResolve(false),
                      ),
                      const SizedBox(width: TickityThemeTokens.s2),
                      TButton(
                        'Keep mine',
                        kind: ButtonKind.primary,
                        shortcut: '1',
                        onPressed: () => widget.onResolve(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
