import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import '../state/prompts.dart';
import 'doc_editor.dart';
import 'issue_list.dart';
import 'issue_query.dart';
import 'milestones_view.dart';
import 'picker.dart';
import 'projects_page.dart';
import 'prompt_dialog.dart';
import 'resources_view.dart';
import 'shell_scope.dart';
import 'status_edit.dart';

/// A project's page: its facts (status and target date, both editable), then tabs. **Overview** is the project's
/// README as an editable Markdown document (the requirements), **Issues** the list and board, **Milestones** where
/// they are made and managed, **Resources** the project's documents.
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
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, nav]),
      builder: (context, _) {
        final ws = controller.workspace, p = ws?.project(project);
        if (ws == null || p == null) return Center(child: TText('No project $project', kind: TextKind.dim));
        final tab = nav.tabOf(project);
        final progress = projectProgress(ws, p);
        final issues = ws.issues.values.where((i) => i.projectId == p.id).length;
        final docs = ws.notes.values
            .where((n) => n.kind == NoteKind.document && n.path.startsWith('${p.folder}/Resources/'))
            .length;
        final commands = ShellCommands.of(context);
        final writable = ws.info.writable;
        final action = switch (tab) {
          ProjectTab.overview => AiPromptButton(
            title: '${p.id} ${p.title}',
            kind: PromptKind.draft,
            build: () {
              final now = controller.workspace, latest = now?.project(p.id);
              return projectDraftPrompt(now ?? ws, latest ?? p, root: controller.root);
            },
          ),
          ProjectTab.issues => TButton(
            'New issue',
            kind: ButtonKind.primary,
            shortcut: 'C',
            onPressed: writable ? commands?.newIssue : null,
          ),
          ProjectTab.milestones => TButton(
            'New milestone',
            kind: ButtonKind.primary,
            onPressed: writable ? () => commands?.newMilestone(project: p.id) : null,
          ),
          ProjectTab.resources => TButton(
            'New document',
            kind: ButtonKind.primary,
            onPressed: writable ? () => commands?.newDocument(folder: '${p.folder}/Resources') : null,
          ),
        };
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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // The title and its line at the left; status, with the target date under it, at the right.
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TText(p.title, kind: TextKind.title, maxLines: 2),
                        const SizedBox(height: TickityThemeTokens.s1),
                        TText('${ws.team(p.teamKey)?.name ?? p.teamKey} · ${p.id}', kind: TextKind.dim),
                        if (p.labels.isNotEmpty ||
                            (writable && (ws.team(p.teamKey)?.projectLabels.isNotEmpty ?? false))) ...[
                          const SizedBox(height: TickityThemeTokens.s3),
                          _ProjectLabels(controller: controller, project: p, writable: writable),
                        ],
                      ],
                    ),
                  ),
                  if (progress.total > 0) ...[
                    const SizedBox(width: TickityThemeTokens.s5),
                    TProgress(progress.done / progress.total, width: 80),
                    const SizedBox(width: TickityThemeTokens.s3),
                    TText('${progress.done}/${progress.total} done', kind: TextKind.dim),
                  ],
                  Container(
                    width: 1,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s5),
                    color: t.border,
                  ),
                  Column(
                    key: const ValueKey('project-facts'),
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      ValueButton(
                        key: const ValueKey('project-status'),
                        label: statusOf(p),
                        leading: StatusIcon(statusGlyphFor(statusOf(p))),
                        onTap: writable ? () => commands?.pick(projectStatusSpec(controller, p)) : null,
                      ),
                      const SizedBox(height: TickityThemeTokens.s1),
                      ValueButton(
                        key: const ValueKey('project-target'),
                        label: p.targetDate == null ? 'Set target date' : 'Target ${p.targetDate}',
                        faint: p.targetDate == null,
                        onTap: writable
                            ? () => commands?.pick(
                                dateSpec(
                                  title: 'Target date · ${p.id}',
                                  current: p.targetDate,
                                  apply: (d) => controller.apply(SetProjectProperty(p.id, 'target_date', d)),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            TTabBar(
              tabs: [
                const TTab('Overview'),
                TTab('Issues', count: issues),
                TTab('Milestones', count: p.milestones.length),
                TTab('Resources', count: docs),
              ],
              selected: tab.index,
              onSelect: (k) => nav.setTab(project, ProjectTab.values[k]),
              trailing: Padding(
                padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
                child: action,
              ),
            ),
            Expanded(
              child: switch (tab) {
                ProjectTab.overview => DocEditor(
                  key: ValueKey('overview-${p.id}'),
                  controller: controller,
                  nav: nav,
                  path: p.readme.path,
                  showTitle: false,
                ),
                ProjectTab.issues => IssueList(
                  key: ValueKey('issues-${p.id}'),
                  controller: controller,
                  nav: nav,
                  viewKey: 'project:${p.id}',
                  query: IssueQuery(project: p.id),
                ),
                ProjectTab.milestones => MilestonesView(
                  key: ValueKey('milestones-${p.id}'),
                  controller: controller,
                  nav: nav,
                  project: p.id,
                ),
                ProjectTab.resources => ResourcesView(
                  key: ValueKey('resources-${p.id}'),
                  controller: controller,
                  nav: nav,
                  groups: [DocGroup('', '${p.folder}/Resources')],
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

/// A project's labels as chips, and a "Label" chooser of its team's project labels.
class _ProjectLabels extends StatelessWidget {
  const _ProjectLabels({required this.controller, required this.project, required this.writable});
  final WorkspaceController controller;
  final Project project;
  final bool writable;

  @override
  Widget build(BuildContext context) {
    final team = controller.workspace?.team(project.teamKey);
    final commands = ShellCommands.of(context);
    return Wrap(
      key: const ValueKey('project-labels'),
      spacing: TickityThemeTokens.s2,
      runSpacing: TickityThemeTokens.s2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final l in project.labels) TChip(l),
        if (writable && team != null && team.projectLabels.isNotEmpty)
          ValueButton(
            key: const ValueKey('project-labels-edit'),
            label: project.labels.isEmpty ? 'Add label' : 'Labels',
            faint: true,
            onTap: () => commands?.pick(
              PickerSpec(
                title: 'Labels · ${project.id}',
                multi: true,
                items: () {
                  final now = controller.workspace?.project(project.id)?.labels ?? const <String>[];
                  return [for (final l in team.projectLabels) PickerItem(l, l, checked: now.contains(l))];
                },
                choose: (it) {
                  final now = [...?controller.workspace?.project(project.id)?.labels];
                  it.checked ? now.remove(it.id) : now.add(it.id);
                  // In the team's order.
                  controller.apply(
                    SetProjectProperty(project.id, 'labels', [
                      for (final l in team.projectLabels)
                        if (now.contains(l)) l,
                    ]),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
