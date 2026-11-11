import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../application/ui/theme.dart';
import '../state/actions.dart';
import '../state/controller.dart';

/// Whether a page's edits are on disk, for the [PathBar].
enum SaveState {
  /// Everything is written.
  saved('Saved'),

  /// Typed, not written yet.
  editing('Editing…'),

  /// Being written.
  saving('Saving…'),

  /// Writing failed (the file changed meanwhile, or was refused).
  failed('Not saved');

  const SaveState(this.label);

  /// What the bar says.
  final String label;
}

/// The bottom of a page that shows a file (an issue, a project's overview, a milestone, a document): where the file
/// is, as a breadcrumb, with "Open in Obsidian"; and, where the page edits it, whether it is saved.
class PathBar extends StatelessWidget {
  /// Creates the bar for the file at [path] (workspace-relative).
  const PathBar({super.key, required this.controller, required this.path, this.state});

  /// App state (the workspace root, for Obsidian).
  final WorkspaceController controller;

  /// Workspace-relative path.
  final String path;

  /// The save state; null for a page whose edits are written at once.
  final SaveState? state;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final parts = path.split('/');
    final last = p.basenameWithoutExtension(parts.last);
    final sep = TextSpan(
      text: '  ›  ',
      style: t.small.copyWith(color: t.textFaint.withValues(alpha: .6)),
    );
    final dot = switch (state) {
      SaveState.saved => t.success,
      SaveState.editing || SaveState.saving => t.warning,
      SaveState.failed => t.danger,
      null => null,
    };
    final root = controller.root;
    return Container(
      key: const ValueKey('path-bar'),
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  for (final part in parts.take(parts.length - 1)) ...[
                    TextSpan(
                      text: part,
                      style: t.small.copyWith(color: t.textFaint),
                    ),
                    sep,
                  ],
                  TextSpan(
                    text: last,
                    style: t.small.copyWith(color: t.textDim, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              key: const ValueKey('path-crumbs'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (state != null && dot != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: TickityThemeTokens.s2 + 1),
            Text(
              state!.label,
              key: const ValueKey('save-status'),
              style: t.small.copyWith(color: state == SaveState.failed ? t.danger : t.textFaint),
            ),
          ],
          if (root != null) ...[
            const SizedBox(width: TickityThemeTokens.s5),
            _Link(
              key: const ValueKey('open-obsidian'),
              label: 'Open in Obsidian',
              onTap: () => unawaited(openInObsidian(p.join(root, path))),
            ),
          ],
        ],
      ),
    );
  }
}

class _Link extends StatefulWidget {
  const _Link({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Text(widget.label, style: t.small.copyWith(color: _hover ? t.accent : t.textFaint)),
      ),
    );
  }
}
