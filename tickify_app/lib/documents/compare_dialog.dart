import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/text_diff.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';

/// Two versions of a document side by side as one comparison (F-40): what the newer one ([newer]) changed since
/// the one it supersedes ([older]), line by line. Frontmatter is left out: it differs by design (status, version).
class CompareDialog extends StatelessWidget {
  /// Creates the dialog.
  const CompareDialog({
    super.key,
    required this.repository,
    required this.older,
    required this.newer,
    required this.onClose,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// The version before, and the newer one: workspace-relative paths.
  final String older, newer;

  /// Closes it.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = repository.workspace;
    final a = ws?.notes[older], b = ws?.notes[newer];
    final from = a == null ? '?' : documentVersion(a), to = b == null ? '?' : documentVersion(b);
    final name = newer.split('/').last.replaceFirst(RegExp(r'\.md$'), '');
    return DialogFrame(
      key: const ValueKey('compare'),
      title: 'Compare · $name $from → $to',
      width: 960,
      onClose: onClose,
      child: SizedBox(
        height: 500,
        child: a == null || b == null
            ? Center(child: Text('One of the versions is no longer in the workspace.', style: t.dim))
            : DiffView(
                lines: diffLines(noteBodyText(a), noteBodyText(b)),
                summary: (added, removed) => added == 0 && removed == 0
                    ? 'No changes between $from and $to.'
                    : 'From $from to $to: +$added −$removed lines',
              ),
      ),
    );
  }
}
