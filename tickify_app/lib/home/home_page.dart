import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../projects/status_glyphs.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'home_rules.dart';
import 'welcome.dart';

/// The workspace home: what you can make, your pods, and the projects in flight. With no pod it points at making
/// the first. (With no workspace, the shell shows the Start view instead.)
class Home extends StatelessWidget {
  /// Creates the home.
  const Home({super.key, required this.repository, required this.nav});

  /// The app state.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final ws = repository.workspace;
        final commands = ShellCommands.of(context);
        final writable = ws?.info.writable ?? false;
        final welcome = ws != null && showsWelcome(ws);
        return ListView(
          key: const ValueKey('home'),
          padding: const EdgeInsets.all(ThemeTokens.s6 + 8),
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!welcome)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TText(ws?.info.title ?? 'TickifyAI', kind: TextKind.title),
                          if (repository.root != null) ...[
                            const SizedBox(height: ThemeTokens.s2),
                            TText(repository.root!, kind: TextKind.mono),
                          ],
                        ],
                      ),
                    if (repository.loading) ...[
                      const SizedBox(height: ThemeTokens.s5),
                      const TText('Loading…', kind: TextKind.dim),
                    ],
                    if (repository.error != null) ...[
                      const SizedBox(height: ThemeTokens.s5),
                      TText('Could not open: ${repository.error}', color: t.danger, maxLines: 3),
                    ],
                    if (ws != null) ...[
                      if (!ws.info.writable) ...[
                        const SizedBox(height: ThemeTokens.s5),
                        Container(
                          key: const ValueKey('home-read-only'),
                          padding: const EdgeInsets.all(ThemeTokens.s5),
                          decoration: BoxDecoration(
                            color: t.warning.withValues(alpha: .08),
                            border: Border.all(color: t.warning.withValues(alpha: .35)),
                            borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Read-only', style: t.heading),
                                    const SizedBox(height: ThemeTokens.s2),
                                    TText('${ws.info.notWritableReason}.', kind: TextKind.dim, maxLines: 3),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (welcome) ...[
                        const SizedBox(height: ThemeTokens.s4),
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: WorkspaceWelcome(ws: ws),
                          ),
                        ),
                      ] else if (ws.info.writable) ...[
                        const SizedBox(height: ThemeTokens.s6),
                        const _Heading('Make something'),
                        Row(
                          children: [
                            for (final (k, a) in [
                              ('New issue', 'Track a piece of work', 'C', commands?.newIssue),
                              ('New project', 'A push toward a goal', null, () => commands?.newProject()),
                              ('New document', 'Research, designs, decisions', null, () => commands?.newDocument()),
                              ('New pod', 'A product or area of work', null, commands?.newPod),
                            ].indexed) ...[
                              if (k > 0) const SizedBox(width: ThemeTokens.s4),
                              Expanded(
                                child: _ActionCard(
                                  key: ValueKey('home-${a.$1.toLowerCase().replaceAll(' ', '-')}'),
                                  title: a.$1,
                                  hint: a.$2,
                                  shortcut: a.$3,
                                  // A project belongs to a pod; an issue and a document need none.
                                  onTap: writable && commands != null && (ws.pods.isNotEmpty || a.$1 != 'New project')
                                      ? a.$4
                                      : null,
                                  highlight: ws.pods.isEmpty && a.$1 == 'New pod',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                      if (ws.pods.isNotEmpty && !welcome) ...[
                        const SizedBox(height: ThemeTokens.s6),
                        const _Heading('Pods'),
                        // The same four columns as Make something, so both grids line up edge to edge.
                        LayoutBuilder(
                          builder: (context, box) {
                            const columns = 4, gap = ThemeTokens.s4;
                            final width = (box.maxWidth - gap * (columns - 1)) / columns;
                            final pods = ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name));
                            return Wrap(
                              spacing: gap,
                              runSpacing: gap,
                              children: [
                                for (final pod in pods)
                                  SizedBox(
                                    width: width,
                                    child: _PodCard(ws: ws, pod: pod, nav: nav),
                                  ),
                              ],
                            );
                          },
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
        if (isUnderway(p)) p,
    ];
    if (active.isEmpty) return const [];
    return [
      const SizedBox(height: ThemeTokens.s6),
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
      padding: const EdgeInsets.only(bottom: ThemeTokens.s4),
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
            duration: ThemeTokens.quick,
            height: 84,
            padding: const EdgeInsets.all(ThemeTokens.s4 + 2),
            decoration: BoxDecoration(
              color: _hover && enabled ? Color.alphaBlend(t.hover, t.raised) : t.raised,
              border: Border.all(color: widget.highlight ? t.accent : t.border),
              borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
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
                const SizedBox(height: ThemeTokens.s2),
                Text(widget.hint, style: t.small, maxLines: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PodCard extends StatefulWidget {
  const _PodCard({required this.ws, required this.pod, required this.nav});
  final Workspace ws;
  final Pod pod;
  final Nav nav;

  @override
  State<_PodCard> createState() => _PodCardState();
}

class _PodCardState extends State<_PodCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final pod = widget.pod, ws = widget.ws;
    final projects = ws.projects.values.where((p) => p.podKey == pod.key).length;
    final open = ws.issues.values
        .where((i) => i.podKey == pod.key && !pod.resolvesBlockers.contains(i.status) && i.status != 'Backlog')
        .length;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('home-pod-${pod.key}'),
        onTap: () => widget.nav.go(PodProjectsTarget(pod.key)),
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          padding: const EdgeInsets.all(ThemeTokens.s4 + 2),
          decoration: BoxDecoration(
            color: _hover ? Color.alphaBlend(t.hover, t.raised) : t.raised,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PodMark(name: pod.name, podKey: pod.key, size: 20),
                  const SizedBox(width: ThemeTokens.s3),
                  Flexible(
                    child: Text(pod.name, style: t.heading, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: ThemeTokens.s3),
                  TChip(pod.key),
                ],
              ),
              const SizedBox(height: ThemeTokens.s3),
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
          duration: ThemeTokens.quick,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              StatusIcon(statusGlyphFor(projectStatus(p))),
              const SizedBox(width: ThemeTokens.s4),
              SizedBox(width: 92, child: TText(p.id, kind: TextKind.mono)),
              Expanded(child: TText(p.title)),
              if (pr.total > 0) ...[
                TProgress(pr.done / pr.total, width: 96),
                const SizedBox(width: ThemeTokens.s3),
                SizedBox(width: 44, child: TText('${pr.done}/${pr.total}', kind: TextKind.small)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
