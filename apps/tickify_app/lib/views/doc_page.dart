import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_editor.dart';

/// A note without a page of its own (a document under `Resources/`, a README): read it, or edit it as Markdown.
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
  Widget build(BuildContext context) {
    final editor = DocEditor(controller: controller, nav: nav, path: path);
    if (controller.workspace?.notes[path]?.kind != NoteKind.template) return editor;
    // A template: say so, and what gets filled in.
    final t = TickifyTheme.of(context);
    final project = path.endsWith('/Templates/Project.md');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('template-hint'),
          margin: const EdgeInsets.fromLTRB(TickityThemeTokens.s6, TickityThemeTokens.s4, TickityThemeTokens.s6, 0),
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: t.accent.withValues(alpha: .08),
            border: Border.all(color: t.accent.withValues(alpha: .3)),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Text(
            '${project ? 'Project overview template' : 'Document template'}: {{title}}, {{date}}, {{team}}'
            '${project ? ', {{id}}' : ''} are filled in when it is used, and the first heading becomes the title.',
            style: t.small.copyWith(color: t.textDim),
          ),
        ),
        Expanded(child: editor),
      ],
    );
  }
}
