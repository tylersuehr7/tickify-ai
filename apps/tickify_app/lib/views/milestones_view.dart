import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'empty_scene.dart';
import 'milestone_page.dart';
import 'shell_scope.dart';
import 'status_edit.dart';

/// A project's milestones, in order: status (click it to change), progress and target date. Click or Enter opens
/// one; "New milestone" makes the next.
class MilestonesView extends StatefulWidget {
  /// Creates the list for [project].
  const MilestonesView({super.key, required this.controller, required this.nav, required this.project});

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// Project ID.
  final String project;

  @override
  State<MilestonesView> createState() => _MilestonesViewState();
}

class _MilestonesViewState extends State<MilestonesView> {
  var _sel = 0;
  ShellScope? _scope;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ShellScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.keys.value = _onKey);
  }

  @override
  void dispose() {
    if (_scope?.keys.value == _onKey) _scope?.keys.value = null;
    super.dispose();
  }

  List<Milestone> get _all => widget.controller.workspace?.project(widget.project)?.milestones.values.toList() ?? [];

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
      listenable: widget.controller,
      builder: (context, _) {
        final ws = widget.controller.workspace, p = ws?.project(widget.project);
        if (ws == null || p == null) return const SizedBox.shrink();
        final commands = ShellCommands.of(context);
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
            const TDivider(),
            Expanded(
              child: ListView(
                key: const ValueKey('milestones-list'),
                padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s2),
                children: [
                  for (final (k, m) in milestones.indexed)
                    _Row(
                      milestone: m,
                      progress: milestoneProgress(ws, p, m.id),
                      selected: k == _sel,
                      onOpen: () => widget.nav.go(MilestoneTarget(p.id, m.id)),
                      onStatus: ws.info.writable
                          ? () => commands?.pick(milestoneStatusSpec(widget.controller, p, m))
                          : null,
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

const _idWidth = 56.0, _progressWidth = 170.0, _dateWidth = 100.0, _statusWidth = 128.0;

class _Heads extends StatelessWidget {
  const _Heads();

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
    const edge = TickityThemeTokens.s4 + TickityThemeTokens.s4 + TickityThemeTokens.s2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(edge, TickityThemeTokens.s3, edge, TickityThemeTokens.s2),
      child: Row(
        children: [
          SizedBox(
            width: _idWidth + 14 + TickityThemeTokens.s4,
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
      ),
    );
  }
}

class _Row extends StatefulWidget {
  const _Row({
    required this.milestone,
    required this.progress,
    required this.selected,
    required this.onOpen,
    required this.onStatus,
  });
  final Milestone milestone;
  final ({int done, int inReview, int total, int left}) progress;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback? onStatus;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final m = widget.milestone, pr = widget.progress;
    final name = m.title.startsWith('${m.id} ') ? m.title.substring(m.id.length + 1) : m.title;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('milestone-${m.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4 + TickityThemeTokens.s2),
          decoration: BoxDecoration(
            color: widget.selected ? t.selected : (_hover ? t.hover : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              StatusIcon(milestoneGlyphFor(m.status)),
              const SizedBox(width: TickityThemeTokens.s4),
              SizedBox(
                width: _idWidth,
                child: TText(m.id, kind: TextKind.mono),
              ),
              Expanded(child: TText(name)),
              SizedBox(
                width: _statusWidth,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ValueButton(
                    key: ValueKey('milestone-status-${m.id}'),
                    label: m.status ?? '—',
                    onTap: widget.onStatus,
                  ),
                ),
              ),
              SizedBox(
                width: _progressWidth,
                child: pr.total == 0
                    ? const TText('No issues', kind: TextKind.small)
                    : Row(
                        children: [
                          TProgress((pr.done + pr.inReview) / pr.total, width: 84),
                          const SizedBox(width: TickityThemeTokens.s3),
                          TText('${pr.done + pr.inReview}/${pr.total}', kind: TextKind.small),
                        ],
                      ),
              ),
              SizedBox(
                width: _dateWidth,
                child: TText(m.note.string('target_date') ?? '—', kind: TextKind.dim),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
