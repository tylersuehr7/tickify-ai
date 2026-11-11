import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'authoring_dialogs.dart';

/// Every keyboard shortcut, by what you are doing (`?` opens it; so does the sidebar footer and the palette).
const shortcutGroups = <(String, List<(String, String)>)>[
  (
    'Anywhere',
    [
      ('Command palette: go anywhere, run anything', '⌘K'),
      ('Search issues and documents', '/'),
      ('New… menu', '⌘N'),
      ('New issue', 'C'),
      ('Go back', 'esc'),
      ('Undo / redo', '⌘Z / ⇧⌘Z'),
      ('Back / forward', '⌘[ / ⌘]'),
      ('Settings', '⌘,'),
      ('This list', '?'),
    ],
  ),
  (
    'Move around',
    [
      ('Next / previous row', 'J / K'),
      ('Open the highlighted row', '↵'),
      ('Go to Triage of the current team', 'G then T'),
      ('Go to its Issues', 'G then I'),
      ('Go to its Projects', 'G then P'),
      ('Go to its Resources', 'G then R'),
    ],
  ),
  (
    'Issues',
    [
      ('Set status', 'S'),
      ('Set priority', 'P'),
      ('Set labels', 'L'),
      ('Set milestone', 'M'),
      ('Blocked by…', 'B'),
      ('Set parent epic', '⇧P'),
      ('Waiting on…', 'W'),
      ('Rename', 'E'),
      ('Peek at the selected issue', 'space'),
      ('Select / extend selection', 'X / ⇧X'),
      ('Open in Obsidian', 'O'),
      ('Copy ID', '⇧⌘C'),
    ],
  ),
  (
    'Documents',
    [
      ('Edit the document you are reading', 'E'),
      ('Back to reading', 'esc / ⌘E'),
      ('Save now (it also saves as you type)', '⌘S'),
    ],
  ),
];

/// The keyboard shortcuts sheet.
class ShortcutsDialog extends StatelessWidget {
  /// Creates the sheet.
  const ShortcutsDialog({super.key, required this.onClose});

  /// Closes it.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    Widget group((String, List<(String, String)>) g) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: TickityThemeTokens.s4, bottom: TickityThemeTokens.s2),
          child: Text(
            g.$1,
            style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textFaint),
          ),
        ),
        for (final (label, keys) in g.$2)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(child: TText(label)),
                for (final (n, k) in keys.split(' ').indexed) ...[
                  if (n > 0) const SizedBox(width: 4),
                  keys.contains(' ') && (k == '/' || k == 'then') ? Text(k, style: t.small) : TKbd(k),
                ],
              ],
            ),
          ),
      ],
    );
    return DialogFrame(
      title: 'Keyboard shortcuts',
      width: 560,
      onClose: onClose,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final g in shortcutGroups) group(g)],
          ),
        ),
      ),
    );
  }
}
