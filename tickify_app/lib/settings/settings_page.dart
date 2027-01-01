import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/settings.dart';
import '../application/version.dart';
import '../common/flat_svg.dart';
import '../common/markdown/markdown_view.dart';
import '../common/markdown/prose_style.dart';
import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/cli_install.dart';
import '../data/workspace_repository.dart';
import '../documents/document_rules.dart';
import '../easter_eggs/finishes.dart';
import '../projects/status_glyphs.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'settings_view_model.dart';

part 'appearance_section.dart';
part 'editor_section.dart';
part 'workflow_tables.dart';
part 'about_section.dart';

/// Settings: **Appearance** (theme and accent, for this computer), **Editor** (how notes' text is set, for this
/// computer too), **Pod** (each pod's statuses and labels, kept in
/// its README), and **About** (version, build, the workspace).
class SettingsPage extends StatefulWidget {
  /// Creates the page.
  const SettingsPage({super.key, required this.repository, required this.nav});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late var _vm = SettingsViewModel(repository: widget.repository, nav: widget.nav);

  @override
  void didUpdateWidget(SettingsPage old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav) {
      _vm.dispose();
      _vm = SettingsViewModel(repository: widget.repository, nav: widget.nav);
    }
  }

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final settings = AppSettingsScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.repository, _vm]),
      builder: (context, _) {
        final ws = widget.repository.workspace;
        final pods = _vm.pods, pod = _vm.pod;
        return ListView(
          key: const ValueKey('settings'),
          padding: const EdgeInsets.fromLTRB(
            ThemeTokens.s6 + 8,
            ThemeTokens.s6,
            ThemeTokens.s6 + 8,
            ThemeTokens.s6 * 2,
          ),
          children: [
            // A column of cards, centred in a wide window.
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const TText('Settings', kind: TextKind.title),
                    const SizedBox(height: ThemeTokens.s2),
                    Text(
                      'Appearance and the editor are for this computer. Each pod\'s settings belong to the workspace, in '
                      'the pod\'s README.',
                      style: t.dim,
                    ),
                    if (settings != null) ...[
                      const SizedBox(height: ThemeTokens.s6),
                      _Section(
                        title: 'Appearance',
                        children: [
                          _Field(
                            label: 'Theme',
                            child: _ThemeTiles(settings: settings),
                          ),
                          const SizedBox(height: ThemeTokens.s5),
                          _Field(
                            label: 'Accent',
                            child: _Swatches(settings: settings),
                          ),
                          const SizedBox(height: ThemeTokens.s5),
                          _Field(
                            label: 'Background',
                            hint: 'The window, canvas and panels are tinted from it, in light and dark.',
                            child: _Backgrounds(settings: settings),
                          ),
                          if (settings.finishesUnlocked) ...[
                            const SizedBox(height: ThemeTokens.s5),
                            _Field(
                              label: 'Finishes',
                              hint:
                                  'A whole look: the tint, the accent, and a little stripe. Pick an accent or a '
                                  'background to go back to yours.',
                              child: _Finishes(settings: settings),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: ThemeTokens.s6),
                      // Its own layer: the preview redraws as sizes change, without the rest of Settings.
                      RepaintBoundary(
                        child: _Section(
                          title: 'Editor',
                          subtitle: 'How notes read and edit: documents, project overviews, milestones and issues.',
                          trailing: TButton(
                            'Reset',
                            key: const ValueKey('editor-reset'),
                            kind: ButtonKind.ghost,
                            onPressed: settings.prose == ProseStyle.standard
                                ? null
                                : () => settings.prose = ProseStyle.standard,
                          ),
                          children: [_EditorText(settings: settings)],
                        ),
                      ),
                      const SizedBox(height: ThemeTokens.s6),
                      _Section(
                        title: 'Library',
                        subtitle:
                            'What the Library shows below the workspace\'s own documents. Each pod and project '
                            'always has its own Library page.',
                        children: [
                          _Field(
                            label: 'Pod libraries',
                            hint: 'Each pod\'s documents, in a section of its own.',
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TSegmented(
                                key: const ValueKey('settings-library-pods'),
                                options: const ['Show', 'Hide'],
                                selected: settings.libraryShowsPods ? 0 : 1,
                                onSelect: (k) {
                                  settings.libraryShowsPods = k == 0;
                                  widget.nav.memory.libraryShowsPods = k == 0;
                                  widget.nav.memoryChanged();
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: ThemeTokens.s5),
                          _Field(
                            label: 'Project libraries',
                            hint: settings.libraryShowsPods
                                ? 'Each project\'s documents, under its pod\'s.'
                                : 'Each project\'s documents, under its pod\'s: shown only with pod libraries.',
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TSegmented(
                                key: const ValueKey('settings-library-projects'),
                                options: const ['Show', 'Hide'],
                                selected: settings.libraryShowsProjects ? 0 : 1,
                                onSelect: (k) {
                                  settings.libraryShowsProjects = k == 0;
                                  widget.nav.memory.libraryShowsProjects = k == 0;
                                  widget.nav.memoryChanged();
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: ThemeTokens.s6),
                      _Section(
                        title: 'Issues',
                        subtitle:
                            'What the workspace\'s Issues lists below the issues that are in no pod. Each pod and '
                            'project always has its own Issues.',
                        children: [
                          _Field(
                            label: 'Pod issues',
                            hint: 'Each pod\'s own issues, in a group of its own.',
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TSegmented(
                                key: const ValueKey('settings-issues-pods'),
                                options: const ['Show', 'Hide'],
                                selected: settings.issuesShowPods ? 0 : 1,
                                onSelect: (k) {
                                  settings.issuesShowPods = k == 0;
                                  widget.nav.memory.issuesShowPods = k == 0;
                                  widget.nav.memoryChanged();
                                },
                              ),
                            ),
                          ),
                          const SizedBox(height: ThemeTokens.s5),
                          _Field(
                            label: 'Project issues',
                            hint: settings.issuesShowPods
                                ? 'Each project\'s issues, under its pod\'s.'
                                : 'Each project\'s issues, under its pod\'s: shown only with pod issues.',
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TSegmented(
                                key: const ValueKey('settings-issues-projects'),
                                options: const ['Show', 'Hide'],
                                selected: settings.issuesShowProjects ? 0 : 1,
                                onSelect: (k) {
                                  settings.issuesShowProjects = k == 0;
                                  widget.nav.memory.issuesShowProjects = k == 0;
                                  widget.nav.memoryChanged();
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (ws != null && pod != null) ...[
                      const SizedBox(height: ThemeTokens.s6),
                      _Section(
                        title: 'Workflow',
                        subtitle: !ws.info.writable
                            ? 'This folder is read-only, so its statuses and labels can be seen but not changed.'
                            : pod.isWorkspace
                            ? 'The statuses and labels of the issues that are in no pod. Each pod has its own.'
                            : 'Each pod\'s workflow: its statuses and labels. Workspace is for the issues in no pod.',
                        // One pod at a time, chosen from a list that searches (any number of pods fits).
                        trailing: ValueButton(
                          key: const ValueKey('settings-pod'),
                          label: pod.name,
                          leading: pod.isWorkspace
                              ? WorkspaceMark(ws.info.title ?? pod.name, size: 16)
                              : PodMark(name: pod.name, podKey: pod.key, size: 16),
                          onTap: pods.length < 2
                              ? null
                              : () => ShellCommands.of(context)?.pick(
                                  PickerSpec(
                                    title: 'Pod',
                                    items: () => [
                                      for (final x in pods)
                                        PickerItem(
                                          x.key,
                                          x.name,
                                          detail: x.isWorkspace ? 'Issues in no pod' : x.key,
                                          leading: x.isWorkspace
                                              ? WorkspaceMark(ws.info.title ?? x.name, size: 16)
                                              : PodMark(name: x.name, podKey: x.key, size: 16),
                                          checked: x.key == pod.key,
                                        ),
                                    ],
                                    choose: (it) => _vm.selectPod(it.id),
                                  ),
                                ),
                        ),
                        children: [
                          _Field(
                            label: 'Issue Statuses',
                            hint:
                                'The issue workflow, in order. The built-in statuses carry TickifyAI\'s rules (triage, claims, '
                                'review, agents), so they can be moved but not renamed or removed. Add your own around them.',
                            child: _Statuses(vm: _vm, pod: pod, writable: ws.info.writable, kind: StatusKind.issue),
                          ),
                          const SizedBox(height: ThemeTokens.s5),
                          _Field(
                            label: 'Issue Labels',
                            hint: 'Renaming or removing a label changes every issue that has it.',
                            child: _Labels(vm: _vm, pod: pod, writable: ws.info.writable, forProjects: false),
                          ),
                          // Projects, and the documents of a pod's Libraries, are a pod's.
                          if (!pod.isWorkspace) ...[
                            const SizedBox(height: ThemeTokens.s5),
                            _Field(
                              label: 'Project Statuses',
                              hint: 'The project workflow, in order. Renaming one renames it on every project that has it.',
                              child: _Statuses(vm: _vm, pod: pod, writable: ws.info.writable, kind: StatusKind.project),
                            ),
                            const SizedBox(height: ThemeTokens.s5),
                            _Field(
                              label: 'Project Labels',
                              hint: 'Labels for projects, apart from issue labels.',
                              child: _Labels(vm: _vm, pod: pod, writable: ws.info.writable, forProjects: true),
                            ),
                            const SizedBox(height: ThemeTokens.s5),
                            _Field(
                              label: 'Document Statuses',
                              hint:
                                  'For the pod\'s Library and its projects\' Libraries, in order; new ones start in the '
                                  'first. A final status makes a document read-only, and only a person sets one: agents '
                                  'draft.',
                              child: _Statuses(
                                vm: _vm,
                                pod: pod,
                                writable: ws.info.writable,
                                kind: StatusKind.document,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    if (ws != null && ws.info.format != null) ...[
                      const SizedBox(height: ThemeTokens.s6),
                      _Section(
                        title: 'Templates',
                        subtitle:
                            'What a new project, issue or document starts from, in every pod. {{title}}, {{date}} and '
                            '{{pod}} (and {{id}} for projects) are filled in; the first heading becomes the title.',
                        children: [_Templates(vm: _vm, writable: ws.info.writable)],
                      ),
                    ],
                    const SizedBox(height: ThemeTokens.s6),
                    _Section(
                      title: 'About',
                      children: [_About(repository: widget.repository)],
                    ),
                    const SizedBox(height: ThemeTokens.s6 * 2),
                    const _MadeBy(),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A titled card.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      key: ValueKey('section-$title'),
      padding: const EdgeInsets.all(ThemeTokens.s5 + 4),
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radiusLg + 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: t.heading.copyWith(fontSize: 15))),
              ?trailing,
            ],
          ),
          if (subtitle != null) ...[const SizedBox(height: ThemeTokens.s2), Text(subtitle!, style: t.small)],
          const SizedBox(height: ThemeTokens.s5),
          ...children,
        ],
      ),
    );
  }
}

/// A label above a control, with optional help.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child, this.hint});
  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textDim),
        ),
        if (hint != null) ...[
          const SizedBox(height: ThemeTokens.s1),
          Text(hint!, style: t.small.copyWith(color: t.textFaint)),
        ],
        const SizedBox(height: ThemeTokens.s3),
        child,
      ],
    );
  }
}

/// The widths of a table's trailing columns, the same on every row so they line up.
const _countWidth = 96.0, _actionsWidth = 210.0;
