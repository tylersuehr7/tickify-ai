import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../document_editor/document_editor.dart';
import '../issues/issue_list.dart';
import '../issues/issue_query.dart';
import '../issues/issue_quick_add.dart';
import '../library/library_page.dart';
import '../library/library_view_model.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import '../shell/view_path_bar.dart';
import 'milestones_view.dart';
import 'status_glyphs.dart';
import 'status_pickers.dart';
import 'title_button.dart';

/// A project's page: its facts (status and target date, both editable), then tabs. **Overview** is the project's
/// README as an editable Markdown document (the requirements), **Issues** the list and board, **Milestones** where
/// they are made and managed, **Library** the project's documents in folders (as every Library, format/v2.md F-33).
class ProjectPage extends StatefulWidget {
  /// Creates the page.
  const ProjectPage({super.key, required this.repository, required this.nav, required this.project});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (holds the selected tab).
  final Nav nav;

  /// Project ID.
  final String project;

  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  WorkspaceRepository get repository => widget.repository;
  Nav get nav => widget.nav;
  String get project => widget.project;

  /// The project's Library: kept here, so the tab bar's buttons make things in it.
  LibraryViewModel? _library;

  LibraryViewModel get library => _library ??= LibraryViewModel(repository: repository, nav: nav, project: project);

  @override
  void didUpdateWidget(ProjectPage old) {
    super.didUpdateWidget(old);
    if (old.project != widget.project || old.repository != widget.repository || old.nav != widget.nav) {
      _library?.dispose();
      _library = null;
    }
  }

  @override
  void dispose() {
    _library?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([repository, nav]),
      builder: (context, _) {
        final ws = repository.workspace, p = ws?.project(project);
        if (ws == null || p == null) return Center(child: TText('No project $project', kind: TextKind.dim));
        final tab = nav.tabOf(project);
        final progress = projectProgress(ws, p);
        final issues = ws.issues.values.where((i) => i.projectId == p.id).length;
        final docs = ws.notes.values
            .where((n) => n.kind == NoteKind.document && n.path.startsWith('${projectLibrary(p)}/'))
            .length;
        final commands = ShellCommands.of(context);
        final writable = ws.info.writable;
        final action = switch (tab) {
          ProjectTab.overview => const SizedBox.shrink(),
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
          ProjectTab.library => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TButton(
                'New folder',
                key: const ValueKey('library-new-folder'),
                onPressed: writable ? () => library.startNew(library.root, folder: true) : null,
              ),
              const SizedBox(width: ThemeTokens.s3),
              TButton(
                'New document',
                key: const ValueKey('library-new-document'),
                kind: ButtonKind.primary,
                onPressed: writable ? () => library.startNew(library.root, folder: false) : null,
              ),
            ],
          ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5 + 4, ThemeTokens.s6, ThemeTokens.s4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // The title and its line at the left; status, with the target date under it, at the right.
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Its name is its README's: a click changes it there, and nothing moves.
                        TitleButton(
                          p.title,
                          key: const ValueKey('project-rename'),
                          onRename: writable && commands != null
                              ? () => commands.pick(
                                  nameSpec(
                                    title: 'Rename ${p.id}',
                                    current: p.title,
                                    apply: (name) => repository.apply(SetProjectProperty(p.id, 'title', name)),
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(height: ThemeTokens.s1),
                        TText('${ws.pod(p.podKey)?.name ?? p.podKey} · ${p.id}', kind: TextKind.dim),
                        if (p.labels.isNotEmpty ||
                            (writable && (ws.pod(p.podKey)?.projectLabels.isNotEmpty ?? false))) ...[
                          const SizedBox(height: ThemeTokens.s3),
                          _ProjectLabels(repository: repository, project: p, writable: writable),
                        ],
                      ],
                    ),
                  ),
                  if (progress.total > 0) ...[
                    const SizedBox(width: ThemeTokens.s5),
                    TProgress(progress.done / progress.total, width: 80),
                    const SizedBox(width: ThemeTokens.s3),
                    TText('${progress.done}/${progress.total} done', kind: TextKind.dim),
                  ],
                  Container(
                    width: 1,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s5),
                    color: t.border,
                  ),
                  Column(
                    key: const ValueKey('project-facts'),
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      StatusButton(
                        key: const ValueKey('project-status'),
                        status: projectStatus(p),
                        glyph: statusGlyphFor(projectStatus(p)),
                        onTap: writable ? () => commands?.pick(projectStatusSpec(repository, p)) : null,
                      ),
                      const SizedBox(height: ThemeTokens.s1),
                      ValueButton(
                        key: const ValueKey('project-target'),
                        label: p.targetDate == null ? 'Set target date' : 'Target ${p.targetDate}',
                        faint: p.targetDate == null,
                        onTap: writable
                            ? () => commands?.pick(
                                dateSpec(
                                  title: 'Target date · ${p.id}',
                                  current: p.targetDate,
                                  apply: (d) => repository.apply(SetProjectProperty(p.id, 'target_date', d)),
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
                TTab('Library', count: docs),
              ],
              selected: tab.index,
              onSelect: (k) => nav.setTab(project, ProjectTab.values[k]),
              trailing: Padding(
                padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
                child: action,
              ),
            ),
            Expanded(
              child: switch (tab) {
                ProjectTab.overview => DocEditor(
                  key: ValueKey('overview-${p.id}'),
                  repository: repository,
                  nav: nav,
                  path: p.readme.path,
                  showTitle: false,
                ),
                ProjectTab.issues => IssueList(
                  key: ValueKey('issues-${p.id}'),
                  repository: repository,
                  nav: nav,
                  viewKey: 'project:${p.id}',
                  query: IssueQuery(project: p.id),
                  header: IssueQuickAdd(
                    key: ValueKey('quick-add-${p.id}'),
                    repository: repository,
                    nav: nav,
                    pod: p.podKey,
                    project: p.id,
                  ),
                ),
                ProjectTab.milestones => MilestonesView(
                  key: ValueKey('milestones-${p.id}'),
                  repository: repository,
                  nav: nav,
                  project: p.id,
                ),
                ProjectTab.library => LibraryPage(
                  key: ValueKey('library-${p.id}'),
                  repository: repository,
                  nav: nav,
                  viewModel: library,
                ),
              },
            ),
            // The Overview's editor shows its file's path; the other tabs, the project's folder.
            if (tab != ProjectTab.overview) ViewPathBar(repository: repository, nav: nav, path: p.folder),
          ],
        );
      },
    );
  }
}

/// A project's labels as chips, and a "Label" chooser of its pod's project labels.
class _ProjectLabels extends StatelessWidget {
  const _ProjectLabels({required this.repository, required this.project, required this.writable});
  final WorkspaceRepository repository;
  final Project project;
  final bool writable;

  @override
  Widget build(BuildContext context) {
    final pod = repository.workspace?.pod(project.podKey);
    final commands = ShellCommands.of(context);
    return Wrap(
      key: const ValueKey('project-labels'),
      spacing: ThemeTokens.s2,
      runSpacing: ThemeTokens.s2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final l in project.labels) TChip(l),
        if (writable && pod != null && pod.projectLabels.isNotEmpty)
          ValueButton(
            key: const ValueKey('project-labels-edit'),
            label: project.labels.isEmpty ? 'Add label' : 'Labels',
            faint: true,
            onTap: () => commands?.pick(
              PickerSpec(
                title: 'Labels · ${project.id}',
                multi: true,
                items: () {
                  final now = repository.workspace?.project(project.id)?.labels ?? const <String>[];
                  return [for (final l in pod.projectLabels) PickerItem(l, l, checked: now.contains(l))];
                },
                choose: (it) {
                  final now = [...?repository.workspace?.project(project.id)?.labels];
                  it.checked ? now.remove(it.id) : now.add(it.id);
                  // In the pod's order.
                  repository.apply(
                    SetProjectProperty(project.id, 'labels', [
                      for (final l in pod.projectLabels)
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
