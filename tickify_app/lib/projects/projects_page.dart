import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'status_glyphs.dart';

/// A team's projects (PRD UX-1): filterable by status, one row each with progress and target date.
/// Click or Enter opens the project's page on its Overview.
class ProjectsPage extends StatefulWidget {
  /// Creates the page.
  const ProjectsPage({super.key, required this.repository, required this.nav, required this.team});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// Team key.
  final String team;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  String? _status; // null: all
  var _sel = 0;
  MainViewKeys? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.handler.value = _onKey);
  }

  @override
  void dispose() {
    if (_scope?.handler.value == _onKey) _scope?.handler.value = null;
    super.dispose();
  }

  /// The team's projects, in the order of the team's project statuses (others last), by ID within a status.
  List<Project> _all(Workspace ws) {
    final order = ws.team(widget.team)?.projectStatuses ?? const <String>[];
    int rank(Project p) => order.contains(projectStatus(p)) ? order.indexOf(projectStatus(p)) : order.length;
    return [
      for (final p in ws.projects.values)
        if (p.teamKey == widget.team) p,
    ]..sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  }

  List<Project> _shown(Workspace ws) {
    return [
      for (final p in _all(ws))
        if (_status == null || projectStatus(p) == _status) p,
    ];
  }

  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final ws = widget.repository.workspace;
    if (ws == null) return KeyEventResult.ignored;
    final shown = _shown(ws);
    if (shown.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.arrowDown) {
      setState(() => _sel = (_sel + 1).clamp(0, shown.length - 1));
    } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
      setState(() => _sel = (_sel - 1).clamp(0, shown.length - 1));
    } else if (key == LogicalKeyboardKey.enter) {
      widget.nav.openProject(shown[_sel.clamp(0, shown.length - 1)].id);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final ws = widget.repository.workspace;
        final team = ws?.team(widget.team);
        if (ws == null || team == null) return const Center(child: TText('No such team', kind: TextKind.dim));
        final all = _all(ws), shown = _shown(ws);
        final commands = ShellCommands.of(context);
        final newProject = TButton(
          'New project',
          kind: ButtonKind.primary,
          onPressed: ws.info.writable ? () => commands?.newProject(team: team.key) : null,
        );
        final counts = <String, int>{};
        for (final p in all) {
          counts[projectStatus(p)] = (counts[projectStatus(p)] ?? 0) + 1;
        }
        final tabs = [
          'All',
          for (final s in team.projectStatuses)
            if (counts.containsKey(s)) s,
          for (final s in counts.keys)
            if (!team.projectStatuses.contains(s)) s, // a status from before the team's list
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Projects',
              subtitle: '${team.name} · ${all.length} ${all.length == 1 ? 'project' : 'projects'}',
              actions: [newProject],
            ),
            // Nothing to list: no bar or headings, only what the empty list says.
            if (all.isNotEmpty) ...[
              ListToolbar(
                count: '${shown.length} ${shown.length == 1 ? 'project' : 'projects'}',
                trailing: [
                  TSegmented(
                    key: const ValueKey('projects-status'),
                    options: tabs,
                    selected: _status == null ? 0 : tabs.indexOf(_status!).clamp(0, tabs.length - 1),
                    onSelect: (k) => setState(() {
                      _status = k == 0 ? null : tabs[k];
                      _sel = 0;
                    }),
                  ),
                ],
              ),
              const _ColumnHeads(),
            ] else
              const TDivider(),
            Expanded(
              child: all.isEmpty
                  ? EmptyScene(
                      key: const ValueKey('projects-empty'),
                      kind: SceneKind.projects,
                      title: 'No projects yet',
                      message: 'A project is a push toward a goal, like "MVP". It gets an overview, milestones, and its own issues.',
                      footer: ws.info.writable ? newProject : null,
                    )
                  : shown.isEmpty
                  ? const EmptyScene(
                      key: ValueKey('projects-none-match'),
                      kind: SceneKind.projects,
                      title: 'None in this status',
                      message: 'No project is in this status right now. Pick another tab to see the rest.',
                    )
                  : ListView(
                      key: const ValueKey('projects-list'),
                      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
                      children: [
                        for (final (k, p) in shown.indexed)
                          _ProjectRow(
                            project: p,
                            progress: projectProgress(ws, p),
                            selected: k == _sel,
                            onOpen: () => widget.nav.openProject(p.id),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

const _idWidth = 92.0, _progressWidth = 150.0, _dateWidth = 92.0;

class _ColumnHeads extends StatelessWidget {
  const _ColumnHeads();

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
    // As an issue list's headings: a band between the bar's line and its own.
    return Container(
      key: const ValueKey('project-columns'),
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4 + ThemeTokens.s4 + ThemeTokens.s2),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14 + ThemeTokens.s4),
          SizedBox(
            width: _idWidth,
            child: Text('ID', style: style),
          ),
          Expanded(child: Text('Project', style: style)),
          SizedBox(
            width: _progressWidth,
            child: Text('Progress', style: style),
          ),
          SizedBox(
            width: _dateWidth,
            child: Text('Target', style: style),
          ),
        ],
      ),
    );
  }
}

class _ProjectRow extends StatefulWidget {
  const _ProjectRow({required this.project, required this.progress, required this.selected, required this.onOpen});
  final Project project;
  final ({int done, int total}) progress;
  final bool selected;
  final VoidCallback onOpen;

  @override
  State<_ProjectRow> createState() => _ProjectRowState();
}

class _ProjectRowState extends State<_ProjectRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final p = widget.project, pr = widget.progress;
    final dim = isFinished(p);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('project-${p.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4 + ThemeTokens.s2),
          decoration: BoxDecoration(
            color: widget.selected ? t.selected : (_hover ? t.hover : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              StatusIcon(statusGlyphFor(projectStatus(p))),
              const SizedBox(width: ThemeTokens.s4),
              SizedBox(
                width: _idWidth,
                child: TText(p.id, kind: TextKind.mono),
              ),
              Expanded(
                child: Row(
                  children: [
                    Flexible(child: TText(p.title, color: dim ? t.textDim : null)),
                    for (final l in p.labels.take(3)) ...[const SizedBox(width: ThemeTokens.s2), TChip(l)],
                  ],
                ),
              ),
              SizedBox(
                width: _progressWidth,
                child: pr.total == 0
                    ? const TText('No issues', kind: TextKind.small)
                    : Row(
                        children: [
                          TProgress(pr.done / pr.total, width: 72),
                          const SizedBox(width: ThemeTokens.s3),
                          TText('${pr.done}/${pr.total}', kind: TextKind.small),
                        ],
                      ),
              ),
              SizedBox(
                width: _dateWidth,
                child: TText(p.targetDate ?? '—', kind: TextKind.dim),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
