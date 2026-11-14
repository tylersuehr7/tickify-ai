import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../data/workspace_repository.dart';
import '../document_editor/document_editor.dart';
import '../shell/nav.dart';

/// A note without a page of its own (a document under `Resources/`, a README): read it, or edit it as Markdown.
class DocPage extends StatelessWidget {
  /// Creates the page.
  const DocPage({super.key, required this.repository, required this.nav, required this.path});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  @override
  Widget build(BuildContext context) {
    final editor = DocEditor(repository: repository, nav: nav, path: path, ownsUndo: true);
    if (repository.workspace?.notes[path]?.kind != NoteKind.template) return editor;
    // A template: say so, and what gets filled in.
    final t = TickifyTheme.of(context);
    final project = path.endsWith('/Templates/Project.md');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('template-hint'),
          margin: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s4, ThemeTokens.s6, 0),
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: t.accent.withValues(alpha: .08),
            border: Border.all(color: t.accent.withValues(alpha: .3)),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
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
