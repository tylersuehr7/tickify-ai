import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'milestone_rules.dart';
import 'status_glyphs.dart';

/// A project's milestones, in order: status (it follows from the milestone's issues, so it is shown, not set),
/// progress and target date, late ones in the warning color. Click or Enter opens one; "New milestone" makes the
/// next.
class MilestonesView extends StatefulWidget {
  /// Creates the list for [project].
  const MilestonesView({super.key, required this.repository, required this.nav, required this.project});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// Project ID.
  final String project;

  @override
  State<MilestonesView> createState() => _MilestonesViewState();
}

class _MilestonesViewState extends State<MilestonesView> {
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

  List<Milestone> get _all => widget.repository.workspace?.project(widget.project)?.milestones.values.toList() ?? [];

  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final all = _all;
    if (all.isEmpty) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.arrowDown) {
      setState(() => _sel = (_sel + 1).clamp(0, all.length - 1));
    } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
      setState(() => _sel = (_sel - 1).clamp(0, all.length - 1));
    } else if (key == LogicalKeyboardKey.enter) {
      widget.nav.go(MilestoneTarget(widget.project, all[_sel.clamp(0, all.length - 1)].id));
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
        final ws = widget.repository.workspace, p = ws?.project(widget.project);
        if (ws == null || p == null) return const SizedBox.shrink();
        final commands = ShellCommands.of(context);
        final today = widget.repository.clock.today();
        final milestones = p.milestones.values.toList();
        if (milestones.isEmpty) {
          return EmptyScene(
            key: const ValueKey('milestones-empty'),
            kind: SceneKind.milestones,
            title: 'No milestones yet',
            message: 'A checkpoint inside the project, like "Public beta". Its issues are grouped under it, with its own progress.',
            footer: ws.info.writable
                ? TButton(
                    'New milestone',
                    kind: ButtonKind.primary,
                    onPressed: () => commands?.newMilestone(project: p.id),
                  )
                : null,
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Heads(),
            Expanded(
              child: ListView(
                key: const ValueKey('milestones-list'),
                padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
                children: [
                  for (final (k, m) in milestones.indexed)
                    _Row(
                      milestone: m,
                      status: milestoneStatus(ws, p, m.id),
                      progress: milestoneProgress(ws, p, m.id),
                      today: today,
                      selected: k == _sel,
                      onOpen: () => widget.nav.go(MilestoneTarget(p.id, m.id)),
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

const _idWidth = 56.0, _progressWidth = 150.0, _dateWidth = 92.0, _statusWidth = 140.0;

class _Heads extends StatelessWidget {
  const _Heads();

  @override
  Widget build(BuildContext context) {
    final style = ListColumnHeads.styleOf(context);
    return ListColumnHeads(
      key: const ValueKey('milestone-columns'),
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4 + ThemeTokens.s4 + ThemeTokens.s2),
      children: [
        const SizedBox(width: 14 + ThemeTokens.s4),
        SizedBox(
          width: _idWidth,
          child: Text('ID', style: style),
        ),
        Expanded(child: Text('Milestone', style: style)),
        SizedBox(
          width: _statusWidth,
          child: Text('Status', style: style),
        ),
        SizedBox(
          width: _progressWidth,
          child: Text('Progress', style: style),
        ),
        SizedBox(
          width: _dateWidth,
          child: Text('Target', style: style),
        ),
      ],
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.milestone,
    required this.status,
    required this.progress,
    required this.today,
    required this.selected,
    required this.onOpen,
  });
  final Milestone milestone;
  final String status, today;
  final ({int done, int inReview, int total, int left}) progress;
  final bool selected;
  final VoidCallback onOpen;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final m = widget.milestone, pr = widget.progress, status = widget.status;
    final date = m.note.string('target_date');
    final closed = status == 'Done' || status == 'Canceled';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('milestone-${m.id}'),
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
              StatusIcon(milestoneGlyphFor(status)),
              const SizedBox(width: ThemeTokens.s4),
              SizedBox(
                width: _idWidth,
                child: TText(m.id, kind: TextKind.mono),
              ),
              Expanded(child: TText(milestoneName(m), color: closed ? t.textDim : null)),
              SizedBox(
                width: _statusWidth,
                child: TText(status, key: ValueKey('milestone-status-${m.id}'), kind: TextKind.dim),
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
                child: TText(
                  date ?? '—',
                  key: ValueKey('milestone-date-${m.id}'),
                  kind: TextKind.dim,
                  color: milestoneOverdue(date, status, widget.today) ? t.warning : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
