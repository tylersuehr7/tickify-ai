import 'package:flutter/widgets.dart';

import 'theme.dart';
import 'widgets.dart';

/// Every component on one screen: the M4 placeholder home, and the subject of the golden tests.
class Gallery extends StatelessWidget {
  /// Creates the gallery.
  const Gallery({super.key});

  /// The statuses shown, including an unknown one.
  static const statuses = ['Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled', 'Weird'];

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.all(TickityThemeTokens.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TText('TickifyAI', kind: TextKind.title),
          const SizedBox(height: TickityThemeTokens.s2),
          const TText('Widget set (TAI-040)', kind: TextKind.dim),
          const SizedBox(height: TickityThemeTokens.s5),
          const TText('Status', kind: TextKind.heading),
          const SizedBox(height: TickityThemeTokens.s3),
          Row(
            children: [
              for (final s in statuses) ...[
                StatusIcon(s),
                const SizedBox(width: TickityThemeTokens.s2),
                TText(s, kind: TextKind.dim),
                const SizedBox(width: TickityThemeTokens.s4),
              ],
            ],
          ),
          const SizedBox(height: TickityThemeTokens.s5),
          const TText('Priority', kind: TextKind.heading),
          const SizedBox(height: TickityThemeTokens.s3),
          Row(
            children: [
              for (var p = 0; p <= 4; p++) ...[PriorityIcon(p), const SizedBox(width: TickityThemeTokens.s4)],
            ],
          ),
          const SizedBox(height: TickityThemeTokens.s5),
          const TText('Chips and buttons', kind: TextKind.heading),
          const SizedBox(height: TickityThemeTokens.s3),
          Row(
            children: [
              const TChip('core'),
              const SizedBox(width: TickityThemeTokens.s2),
              TChip('agents', color: t.accent),
              const SizedBox(width: TickityThemeTokens.s4),
              TButton('Create', kind: ButtonKind.primary, shortcut: 'C', onPressed: () {}),
              const SizedBox(width: TickityThemeTokens.s2),
              TButton('Filter', onPressed: () {}),
              const SizedBox(width: TickityThemeTokens.s2),
              TButton('More', kind: ButtonKind.ghost, onPressed: () {}),
              const SizedBox(width: TickityThemeTokens.s2),
              const TButton('Disabled'),
            ],
          ),
          const SizedBox(height: TickityThemeTokens.s5),
          const SizedBox(width: 320, child: TInput(placeholder: 'Search issues…')),
          const SizedBox(height: TickityThemeTokens.s5),
          const TPanel(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TText('TAI-040', kind: TextKind.mono),
                SizedBox(width: TickityThemeTokens.s3),
                TText('App scaffold, widget set and themes'),
              ],
            ),
          ),
          const SizedBox(height: TickityThemeTokens.s5),
          const TDivider(),
        ],
      ),
    );
  }
}
