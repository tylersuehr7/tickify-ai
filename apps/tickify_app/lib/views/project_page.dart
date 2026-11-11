import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_editor.dart';
import 'issue_list.dart';
import 'issue_query.dart';
import 'projects_page.dart';
import 'resources_view.dart';
import 'shell_scope.dart';

/// A project's page: its facts, then tabs. **Overview** is the project's README as an editable Markdown document (the
/// requirements), **Issues** the list and board, **Resources** the project's documents.
class ProjectPage extends StatelessWidget {
  /// Creates the page.
  const ProjectPage({super.key, required this.controller, required this.nav, required this.project});

  /// App state.
  final WorkspaceController controller;

  /// Navigation (holds the selected tab).
  final Nav nav;

  /// Project ID.
  final String project;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, nav]),
      builder: (context, _) {
        final ws = controller.workspace, p = ws?.project(project);
        if (ws == null || p == null) return Center(child: TText('No project $project', kind: TextKind.dim));
        final tab = nav.tabOf(project);
        final progress = projectProgress(ws, p);
        final issues = ws.issues.values.where((i) => i.projectId == p.id).length;
        final docs = ws.notes.values
            .where((n) => n.kind == NoteKind.document && n.path.startsWith('${p.folder}/'))
            .length;
        final commands = ShellCommands.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TickityThemeTokens.s6,
                TickityThemeTokens.s5 + 4,
                TickityThemeTokens.s6,
                TickityThemeTokens.s4,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TText(p.id, kind: TextKind.mono),
                      const SizedBox(width: TickityThemeTokens.s3),
                      TText(ws.team(p.teamKey)?.name ?? p.teamKey, kind: TextKind.small),
                    ],
                  ),
                  const SizedBox(height: TickityThemeTokens.s2),
                  TText(p.title, kind: TextKind.title, maxLines: 2),
                  const SizedBox(height: TickityThemeTokens.s3),
                  Row(
                    children: [
                      StatusIcon(statusGlyphFor(statusOf(p))),
                      const SizedBox(width: TickityThemeTokens.s3),
                      TText(statusOf(p), kind: TextKind.dim),
                      if (p.lead != null) ...[const _Dot(), TText('Lead ${p.lead}', kind: TextKind.dim)],
                      if (p.targetDate != null) ...[const _Dot(), TText('Target ${p.targetDate}', kind: TextKind.dim)],
                      if (progress.total > 0) ...[
                        const _Dot(),
                        TProgress(progress.done / progress.total, width: 64),
                        const SizedBox(width: TickityThemeTokens.s3),
                        TText('${progress.done}/${progress.total} done', kind: TextKind.dim),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            TTabBar(
              tabs: [
                const TTab('Overview'),
                TTab('Issues', count: issues),
                TTab('Resources', count: docs),
              ],
              selected: tab.index,
              onSelect: (k) => nav.setTab(project, ProjectTab.values[k]),
              trailing: tab == ProjectTab.issues
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
                      child: TButton(
                        'New issue',
                        kind: ButtonKind.primary,
                        shortcut: 'C',
                        onPressed: ws.info.writable ? commands?.newIssue : null,
                      ),
                    )
                  : null,
            ),
            Expanded(
              child: switch (tab) {
                ProjectTab.overview => DocEditor(
                  key: ValueKey('overview-${p.id}'),
                  controller: controller,
                  nav: nav,
                  path: p.readme.path,
                  showTitle: false,
                  showPath: false,
                ),
                ProjectTab.issues => IssueList(
                  key: ValueKey('issues-${p.id}'),
                  controller: controller,
                  nav: nav,
                  viewKey: 'project:${p.id}',
                  query: IssueQuery(project: p.id),
                ),
                ProjectTab.resources => ResourcesView(
                  key: ValueKey('resources-${p.id}'),
                  controller: controller,
                  nav: nav,
                  groups: [DocGroup('', p.folder)],
                  createFolder: '${p.folder}/Resources',
                ),
              },
            ),
          ],
        );
      },
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
      child: Container(
        width: 3,
        height: 3,
        decoration: BoxDecoration(color: t.textFaint, shape: BoxShape.circle),
      ),
    );
  }
}
