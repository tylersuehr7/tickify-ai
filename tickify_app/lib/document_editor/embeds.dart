import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../issues/issue_list.dart';
import '../shell/nav.dart';

/// The project and milestone a `Board.base#<view>` embed target points to (OB-6, TO-9), or null if it isn't one.
/// The path may be full or a suffix (`Board.base#M1`); a suffix several projects match goes to the project the
/// embedding note [fromPath] is in. A view that isn't a milestone ID means the whole project.
({Project project, String? milestone})? boardEmbedTarget(Workspace ws, String target, {String? fromPath}) {
  final hash = target.indexOf('#');
  final path = (hash < 0 ? target : target.substring(0, hash)).trim();
  final view = hash < 0 ? null : target.substring(hash + 1).trim();
  if (!path.endsWith('.base')) return null;
  final matches = [
    for (final p in ws.projects.values)
      if (p.boardPath != null && (p.boardPath == path || p.boardPath!.endsWith('/$path'))) p,
  ];
  if (matches.isEmpty) return null;
  final project = matches.length == 1
      ? matches.single
      : matches.where((p) => fromPath != null && fromPath.startsWith('${p.folder}/')).firstOrNull;
  if (project == null) return null;
  return (project: project, milestone: project.milestones.containsKey(view) ? view : null);
}

/// A builder for [MarkdownView.embed] in the note at [fromPath]: board embeds become [EmbeddedIssueList]s, images
/// in the workspace are shown.
Widget? Function(String target) noteEmbeds(WorkspaceRepository c, Nav nav, {required String fromPath}) {
  final boards = boardEmbeds(c, nav, fromPath: fromPath);
  return (target) => boards(target) ?? imageEmbed(c, target, fromPath: fromPath);
}

const _imageTypes = {'.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'};

/// The image [target] points to (a path beside [fromPath], or a link the workspace resolves), shown at most 520 high;
/// null when it is not an image in the workspace.
Widget? imageEmbed(WorkspaceRepository c, String target, {required String fromPath}) {
  final ws = c.workspace, root = c.root;
  final name = target.split('|').first.split('#').first.trim();
  if (ws == null || root == null || !_imageTypes.contains(p.extension(name).toLowerCase())) return null;
  final beside = p.posix.normalize(p.posix.join(p.posix.dirname(fromPath), name));
  final resolved = ws.otherPaths.contains(beside) ? beside : _resolved(ws, name);
  if (resolved == null) return null;
  return Align(
    key: ValueKey('image-$resolved'),
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 520),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ThemeTokens.radius),
        child: Image.file(
          File(p.join(root, resolved)),
          fit: BoxFit.contain,
          errorBuilder: (context, _, _) => TText('Can\'t show ${p.basename(resolved)}', kind: TextKind.dim),
        ),
      ),
    ),
  );
}

String? _resolved(Workspace ws, String name) {
  final r = ws.resolver.resolve(name);
  return r is Resolved ? r.path : null;
}

/// A builder for [MarkdownView.embed]: board embeds become [EmbeddedIssueList]s.
Widget? Function(String target) boardEmbeds(WorkspaceRepository c, Nav nav, {String? fromPath}) => (target) {
  final ws = c.workspace;
  final to = ws == null ? null : boardEmbedTarget(ws, target, fromPath: fromPath);
  return to == null ? null : EmbeddedIssueList(repository: c, nav: nav, project: to.project, milestone: to.milestone);
};

/// A milestone's (or project's) issues in work order, embedded in a page. Click selects, double click opens.
class EmbeddedIssueList extends StatelessWidget {
  /// Creates the list.
  const EmbeddedIssueList({
    super.key,
    required this.repository,
    required this.nav,
    required this.project,
    this.milestone,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// The project.
  final Project project;

  /// The milestone, or null for the whole project.
  final String? milestone;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = repository.workspace!;
    final issues = ws.index.workOrder(project, milestone: milestone);
    final name = milestone == null ? project.title : project.milestones[milestone]!.title;
    return Container(
      key: ValueKey('embed-${project.id}-${milestone ?? 'all'}'),
      decoration: BoxDecoration(
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.surface,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
            child: Row(
              children: [
                Expanded(child: TText('$name · ${issues.length}', kind: TextKind.small)),
                TButton(
                  'Open',
                  kind: ButtonKind.ghost,
                  onPressed: () =>
                      nav.go(milestone == null ? ProjectTarget(project.id) : MilestoneTarget(project.id, milestone!)),
                ),
              ],
            ),
          ),
          if (issues.isEmpty)
            const Padding(
              padding: EdgeInsets.all(ThemeTokens.s4),
              child: TText('No issues', kind: TextKind.dim),
            ),
          for (final i in issues)
            SizedBox(
              height: ThemeTokens.rowHeight,
              child: IssueRowView(
                ws: ws,
                issue: i,
                selected: i.id == nav.selection.current,
                onTap: () => nav.selection.select(i.id),
                onOpen: () => nav.go(IssueTarget(i.id)),
              ),
            ),
        ],
      ),
    );
  }
}
