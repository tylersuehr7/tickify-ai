import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../common/widgets.dart';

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
    'Tabs and windows',
    [
      ('New tab, on the page shown', '⌘T'),
      ('Open in a new tab', '⌘ click'),
      ('Next / previous tab', '⇧⌘] / ⇧⌘['),
      ('Go to a tab (9: the last)', '⌘1 … ⌘9'),
      ('Close the tab (the window, with one)', '⌘W'),
      ('New window', '⇧⌘N'),
    ],
  ),
  (
    'Move around',
    [
      ('Next / previous row', 'J / K'),
      ('Open the highlighted row', '↵'),
      ('Go to Triage of the current pod (or of all pods)', 'G then T'),
      ('Go to its Issues', 'G then I'),
      ('Go to its Projects', 'G then P'),
      ('Go to its Library', 'G then D'),
      ('Go to the workspace Library', 'G then L'),
      ('Go to Agents', 'G then A'),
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
      ('Waiting on Human', 'W'),
      ('Rename', 'E'),
      ('Peek at the selected issue', 'space'),
      ('Select / extend selection', 'X / ⇧X'),
      ('Copy ID', '⇧⌘C'),
    ],
  ),
  (
    'Documents',
    [
      ('Edit the document you are reading', 'E'),
      ('Insert a heading, list, table, image…', '/'),
      ('Link to an issue, document or project', '[['),
      ('Bold / italic / code', '⌘B / ⌘I / ⌘E'),
      ('Link / strikethrough', '⌘K / ⇧⌘X'),
      ('Nest / unnest a list item', 'tab / ⇧tab'),
      ('Select the block; again: back to reading', 'esc'),
      ('Extend the selection', '⇧↑ / ⇧↓'),
      ('Move the selected blocks', '⌥⇧↑ / ⌥⇧↓'),
      ('Copy, cut, paste, duplicate blocks', '⌘C ⌘X ⌘V ⌘D'),
      ('Undo / redo in the document', '⌘Z / ⇧⌘Z'),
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
          padding: const EdgeInsets.only(top: ThemeTokens.s4, bottom: ThemeTokens.s2),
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
                  keys.contains(' ') && (k == '/' || k == 'then' || k == '…') ? Text(k, style: t.small) : TKbd(k),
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
