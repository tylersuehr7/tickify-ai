import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../issues/issue_list.dart';
import '../shell/nav.dart';

/// The project and milestone an embed target lists the issues of (OB-6, TO-9), or null if it isn't one: an embedded
/// milestone (`![[P-ORB-001-M1]]`) shows that milestone's issues, an embedded project README
/// (`![[Pods/ORB/Projects/P-ORB-001/README|P-ORB-001]]`) the whole project's.
({Project project, String? milestone})? boardEmbedTarget(Workspace ws, String target, {String? fromPath}) {
  final name = target.split('|').first.split('#').first.trim();
  if (name.isEmpty) return null;
  final r = ws.resolver.resolve(name);
  if (r is! Resolved) return null;
  for (final project in ws.projects.values) {
    if (project.readme.path == r.path) return (project: project, milestone: null);
    for (final m in project.milestones.values) {
      if (m.note.path == r.path) return (project: project, milestone: m.id);
    }
  }
  return null;
}

/// A builder for [MarkdownView.embed] in the note at [fromPath]: embedded projects and milestones become
/// [EmbeddedIssueList]s, images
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

/// A builder for [MarkdownView.embed]: embedded projects and milestones become [EmbeddedIssueList]s.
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
                now: repository.clock.now(),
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
