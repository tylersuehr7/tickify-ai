import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'embeds.dart';
import 'markdown_view.dart';

/// A note shown read-only (a doc, a README): its body, with links that open their targets and board embeds.
class DocPage extends StatelessWidget {
  /// Creates the page.
  const DocPage({super.key, required this.controller, required this.nav, required this.path});

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ws = controller.workspace;
      final n = ws?.notes[path];
      if (ws == null || n == null) return Center(child: TText('$path is not in the workspace', kind: TextKind.dim));
      String? resolve(String target) {
        final r = ws.resolver.resolve(target.split('#').first);
        return r is Resolved ? r.path : null;
      }

      return ListView(
        key: const ValueKey('doc'),
        padding: const EdgeInsets.fromLTRB(
          TickityThemeTokens.s6,
          TickityThemeTokens.s5,
          TickityThemeTokens.s6,
          TickityThemeTokens.s6,
        ),
        children: [
          TText(path, kind: TextKind.small, maxLines: null),
          const SizedBox(height: TickityThemeTokens.s3),
          TText(n.h1 ?? path.split('/').last, kind: TextKind.title, maxLines: null),
          const SizedBox(height: TickityThemeTokens.s4),
          MarkdownView(
            noteBody(n),
            embed: boardEmbeds(controller, nav, fromPath: path),
            linkable: (t) => resolve(t) != null,
            onLink: (t) {
              final to = resolve(t);
              if (to != null) nav.go(targetForPath(ws, to));
            },
          ),
        ],
      );
    },
  );
}
