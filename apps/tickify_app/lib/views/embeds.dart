import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'issue_list.dart';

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

/// A builder for [MarkdownView.embed]: board embeds become [EmbeddedIssueList]s.
Widget? Function(String target) boardEmbeds(WorkspaceController c, Nav nav, {String? fromPath}) => (target) {
  final ws = c.workspace;
  final to = ws == null ? null : boardEmbedTarget(ws, target, fromPath: fromPath);
  return to == null ? null : EmbeddedIssueList(controller: c, nav: nav, project: to.project, milestone: to.milestone);
};

/// A milestone's (or project's) issues in work order, embedded in a page. Click selects, double click opens.
class EmbeddedIssueList extends StatelessWidget {
  /// Creates the list.
  const EmbeddedIssueList({
    super.key,
    required this.controller,
    required this.nav,
    required this.project,
    this.milestone,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// The project.
  final Project project;

  /// The milestone, or null for the whole project.
  final String? milestone;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = controller.workspace!;
    final issues = ws.index.workOrder(project, milestone: milestone);
    final name = milestone == null ? project.title : project.milestones[milestone]!.title;
    return Container(
      key: ValueKey('embed-${project.id}-${milestone ?? 'all'}'),
      decoration: BoxDecoration(
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: t.surface,
            padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s2),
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
              padding: EdgeInsets.all(TickityThemeTokens.s4),
              child: TText('No issues', kind: TextKind.dim),
            ),
          for (final i in issues)
            SizedBox(
              height: TickityThemeTokens.rowHeight,
              child: IssueRowView(
                ws: ws,
                issue: i,
                selected: i.id == controller.selectedIssue,
                onTap: () => controller.select(i.id),
                onOpen: () => nav.go(IssueTarget(i.id)),
              ),
            ),
        ],
      ),
    );
  }
}
