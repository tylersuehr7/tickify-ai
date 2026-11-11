import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'projects_page.dart';
import 'shell_scope.dart';

/// The workspace home: what you can make, your teams, and the projects in flight. With no workspace it is the way to
/// open one; with no team it points at making the first.
class Home extends StatelessWidget {
  /// Creates the home.
  const Home({super.key, required this.controller, required this.nav});

  /// The app state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  Future<void> _pick() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Open workspace');
    if (dir != null) await controller.open(dir);
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ws = controller.workspace;
        final commands = ShellCommands.of(context);
        final writable = ws?.info.writable ?? false;
        return ListView(
          key: const ValueKey('home'),
          padding: const EdgeInsets.all(TickityThemeTokens.s6 + 8),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TText(ws?.info.title ?? 'TickifyAI', kind: TextKind.title),
                              if (controller.root != null) ...[
                                const SizedBox(height: TickityThemeTokens.s2),
                                TText(controller.root!, kind: TextKind.mono),
                              ],
                            ],
                          ),
                        ),
                        TButton(
                          ws == null ? 'Open workspace…' : 'Open another…',
                          kind: ws == null ? ButtonKind.primary : ButtonKind.secondary,
                          onPressed: controller.loading ? null : _pick,
                        ),
                      ],
                    ),
                    if (controller.loading) ...[
                      const SizedBox(height: TickityThemeTokens.s5),
                      const TText('Loading…', kind: TextKind.dim),
                    ],
                    if (controller.error != null) ...[
                      const SizedBox(height: TickityThemeTokens.s5),
                      TText('Could not open: ${controller.error}', color: t.danger, maxLines: 3),
                    ],
                    if (ws != null) ...[
                      if (!ws.info.writable) ...[
                        const SizedBox(height: TickityThemeTokens.s5),
                        Container(
                          key: const ValueKey('home-read-only'),
                          padding: const EdgeInsets.all(TickityThemeTokens.s5),
                          decoration: BoxDecoration(
                            color: t.warning.withValues(alpha: .08),
                            border: Border.all(color: t.warning.withValues(alpha: .35)),
                            borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ws.info.canInitialize
                                          ? 'This folder is not a TickifyAI workspace yet'
                                          : 'Read-only',
                                      style: t.heading,
                                    ),
                                    const SizedBox(height: TickityThemeTokens.s2),
                                    TText(
                                      ws.info.canInitialize
                                          ? 'You can browse it. To track work here, make it a workspace: TickifyAI adds two lines to README.md and changes nothing else.'
                                          : '${ws.info.notWritableReason}.',
                                      kind: TextKind.dim,
                                      maxLines: 3,
                                    ),
                                  ],
                                ),
                              ),
                              if (ws.info.canInitialize && commands?.initWorkspace != null) ...[
                                const SizedBox(width: TickityThemeTokens.s5),
                                TButton(
                                  'Make TickifyAI workspace…',
                                  key: const ValueKey('home-init'),
                                  kind: ButtonKind.primary,
                                  onPressed: commands!.initWorkspace,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      if (ws.info.writable) ...[
                        const SizedBox(height: TickityThemeTokens.s6),
                        const _Heading('Make something'),
                        Row(
                          children: [
                            for (final (k, a) in [
                              ('New issue', 'Track a piece of work', 'C', commands?.newIssue),
                              ('New project', 'A push toward a goal', null, () => commands?.newProject()),
                              ('New document', 'Research, designs, decisions', null, () => commands?.newDocument()),
                              ('New team', 'A product or area of work', null, commands?.newTeam),
                            ].indexed) ...[
                              if (k > 0) const SizedBox(width: TickityThemeTokens.s4),
                              Expanded(
                                child: _ActionCard(
                                  key: ValueKey('home-${a.$1.toLowerCase().replaceAll(' ', '-')}'),
                                  title: a.$1,
                                  hint: a.$2,
                                  shortcut: a.$3,
                                  onTap: writable && commands != null && (ws.teams.isNotEmpty || a.$1 == 'New team')
                                      ? a.$4
                                      : null,
                                  highlight: ws.teams.isEmpty && a.$1 == 'New team',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                      if (ws.teams.isEmpty && ws.info.writable)
                        Padding(
                          padding: const EdgeInsets.only(top: TickityThemeTokens.s5),
                          child: TText(
                            'This workspace has no teams yet. Start by creating one: issues, projects and documents all belong to a team.',
                            kind: TextKind.dim,
                            maxLines: 2,
                          ),
                        )
                      else if (ws.teams.isNotEmpty) ...[
                        const SizedBox(height: TickityThemeTokens.s6),
                        const _Heading('Teams'),
                        Wrap(
                          spacing: TickityThemeTokens.s4,
                          runSpacing: TickityThemeTokens.s4,
                          children: [for (final team in ws.teams.values) _TeamCard(ws: ws, team: team, nav: nav)],
                        ),
                        ..._activeProjects(context, ws),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _activeProjects(BuildContext context, Workspace ws) {
    final active = [
      for (final p in ws.projects.values)
        if (statusOf(p) == 'Active') p,
    ];
    if (active.isEmpty) return const [];
    return [
      const SizedBox(height: TickityThemeTokens.s6),
      const _Heading('Active projects'),
      for (final p in active)
        _ProjectLine(
          project: p,
          progress: projectProgress(ws, p),
          onTap: () => nav.openProject(p.id, tab: ProjectTab.issues),
        ),
    ];
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: TickityThemeTokens.s4),
      child: Text(
        text,
        style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textFaint),
      ),
    );
  }
}

class _ActionCard extends StatefulWidget {
  const _ActionCard({
    super.key,
    required this.title,
    required this.hint,
    this.shortcut,
    this.onTap,
    this.highlight = false,
  });
  final String title, hint;
  final String? shortcut;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Opacity(
          opacity: enabled ? 1 : .5,
          child: AnimatedContainer(
            duration: TickityThemeTokens.quick,
            height: 84,
            padding: const EdgeInsets.all(TickityThemeTokens.s4 + 2),
            decoration: BoxDecoration(
              color: _hover && enabled ? Color.alphaBlend(t.hover, t.raised) : t.raised,
              border: Border.all(color: widget.highlight ? t.accent : t.border),
              borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(widget.title, style: t.heading.copyWith(fontSize: 13.5))),
                    if (widget.shortcut != null) TKbd(widget.shortcut!),
                  ],
                ),
                const SizedBox(height: TickityThemeTokens.s2),
                Text(widget.hint, style: t.small, maxLines: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamCard extends StatefulWidget {
  const _TeamCard({required this.ws, required this.team, required this.nav});
  final Workspace ws;
  final Team team;
  final Nav nav;

  @override
  State<_TeamCard> createState() => _TeamCardState();
}

class _TeamCardState extends State<_TeamCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final team = widget.team, ws = widget.ws;
    final projects = ws.projects.values.where((p) => p.teamKey == team.key).length;
    final open = ws.issues.values
        .where((i) => i.teamKey == team.key && !team.resolvesBlockers.contains(i.status) && i.status != 'Backlog')
        .length;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('home-team-${team.key}'),
        onTap: () => widget.nav.go(TeamProjectsTarget(team.key)),
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          width: 280,
          padding: const EdgeInsets.all(TickityThemeTokens.s4 + 2),
          decoration: BoxDecoration(
            color: _hover ? Color.alphaBlend(t.hover, t.raised) : t.raised,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(team.name, style: t.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: TickityThemeTokens.s3),
                  TChip(team.key),
                ],
              ),
              const SizedBox(height: TickityThemeTokens.s3),
              Text('$projects ${projects == 1 ? 'project' : 'projects'} · $open in flight', style: t.small),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectLine extends StatefulWidget {
  const _ProjectLine({required this.project, required this.progress, required this.onTap});
  final Project project;
  final ({int done, int total}) progress;
  final VoidCallback onTap;

  @override
  State<_ProjectLine> createState() => _ProjectLineState();
}

class _ProjectLineState extends State<_ProjectLine> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final p = widget.project, pr = widget.progress;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('home-project-${p.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              StatusIcon(statusGlyphFor(statusOf(p))),
              const SizedBox(width: TickityThemeTokens.s4),
              SizedBox(width: 92, child: TText(p.id, kind: TextKind.mono)),
              Expanded(child: TText(p.title)),
              if (pr.total > 0) ...[
                TProgress(pr.done / pr.total, width: 96),
                const SizedBox(width: TickityThemeTokens.s3),
                SizedBox(width: 44, child: TText('${pr.done}/${pr.total}', kind: TextKind.small)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
