import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../theme.dart';
import 'copy_button.dart';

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

/// One step of a [PathBar]'s breadcrumb: its label, and where a click goes (none: plain text).
typedef Crumb = ({String label, VoidCallback? onTap});

/// The bottom of a page that shows a file (an issue, a project's overview, a milestone, a document): where the file
/// is, as a breadcrumb; and, where the page edits it, whether it is saved.
class PathBar extends StatelessWidget {
  /// Creates the bar for the file at [path] (workspace-relative).
  const PathBar({super.key, required this.path, this.state, this.crumbs, this.actions = const [], this.onCopyPath});

  /// Copies the file's full path on disk (a button right after the breadcrumb); none without it.
  final Future<void> Function()? onCopyPath;

  /// Small actions at the right end (History, Share).
  final List<Widget> actions;

  /// Where the page is in the app, instead of the file's folders (an issue: Team › Issues › ID Title).
  final List<Crumb>? crumbs;

  /// Workspace-relative path.
  final String path;

  /// The save state; null for a page whose edits are written at once.
  final SaveState? state;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final parts = path.split('/');
    final steps =
        crumbs ??
        [
          // A library's folder reads as what it is.
          for (final part in parts.take(parts.length - 1)) (label: part == '_Library' ? 'Library' : part, onTap: null),
          (label: p.basenameWithoutExtension(parts.last), onTap: null),
        ];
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
    return Container(
      key: const ValueKey('path-bar'),
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              key: const ValueKey('path-crumbs'),
              children: [
                for (final (k, step) in steps.indexed) ...[
                  if (k > 0) Text.rich(sep),
                  Flexible(
                    child: _Crumb(
                      key: ValueKey('crumb-${step.label}'),
                      label: step.label,
                      last: k == steps.length - 1,
                      onTap: step.onTap,
                    ),
                  ),
                ],
                // The file's full path on disk, to paste into a terminal, an editor or a chat.
                if (onCopyPath case final copy?) ...[
                  const SizedBox(width: ThemeTokens.s2),
                  CopyButton(key: const ValueKey('copy-path'), label: 'Copy path', onCopy: copy),
                ],
              ],
            ),
          ),
          if (state != null && dot != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: ThemeTokens.s2 + 1),
            Text(
              state!.label,
              key: const ValueKey('save-status'),
              style: t.small.copyWith(color: state == SaveState.failed ? t.danger : t.textFaint),
            ),
          ],
          for (final action in actions) ...[const SizedBox(width: ThemeTokens.s5), action],
        ],
      ),
    );
  }
}

class _Crumb extends StatefulWidget {
  const _Crumb({super.key, required this.label, required this.last, this.onTap});
  final String label;
  final bool last;
  final VoidCallback? onTap;

  @override
  State<_Crumb> createState() => _CrumbState();
}

class _CrumbState extends State<_Crumb> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final text = Text(
      widget.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.last
          ? t.small.copyWith(color: t.textDim, fontWeight: FontWeight.w600)
          : t.small.copyWith(color: _hover ? t.text : t.textFaint),
    );
    if (widget.onTap == null) return text;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: text),
    );
  }
}

/// A small text action at the right end of a [PathBar]; [onTap] gets the action's rectangle (to hang a menu from it).
class PathBarAction extends StatefulWidget {
  /// Creates the action.
  const PathBarAction(this.label, {super.key, required this.onTap});

  /// What it says.
  final String label;

  /// What a click does.
  final void Function(Rect anchor) onTap;

  @override
  State<PathBarAction> createState() => _PathBarActionState();
}

class _PathBarActionState extends State<PathBarAction> {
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
        onTap: () {
          final box = context.findRenderObject() as RenderBox;
          widget.onTap(box.localToGlobal(Offset.zero) & box.size);
        },
        child: Text(widget.label, style: t.small.copyWith(color: _hover ? t.text : t.textDim)),
      ),
    );
  }
}
