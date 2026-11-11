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
import 'prompt_dialog.dart';
import 'shell_scope.dart';
import 'status_edit.dart';

/// Progress for a milestone (UX-11): Done and In Review against the total. Statuses that resolve blockers without
/// being Done or In Review (Canceled) are left out of the total.
({int done, int inReview, int total, int left}) milestoneProgress(Workspace ws, Project p, String milestone) {
  final team = ws.team(p.teamKey);
  final closed = {...?team?.resolvesBlockers}..removeAll(const {'Done', 'In Review'});
  final issues = ws.index.workOrder(p, milestone: milestone);
  final counted = issues.where((i) => !closed.contains(i.status)).toList();
  return (
    done: counted.where((i) => i.status == 'Done').length,
    inReview: counted.where((i) => i.status == 'In Review').length,
    total: counted.length,
    left: issues.length - counted.length,
  );
}

/// The milestone page (UX-11). Overview: progress, then the note (Goal, exit criteria, the issues embed, Summary).
/// Issues: the filterable list or board. The last tab shown is kept per milestone.
class MilestonePage extends StatefulWidget {
  /// Creates the page.
  const MilestonePage({
    super.key,
    required this.controller,
    required this.nav,
    required this.project,
    required this.milestone,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// Project ID.
  final String project;

  /// Milestone ID.
  final String milestone;

  @override
  State<MilestonePage> createState() => _MilestonePageState();
}

class _MilestonePageState extends State<MilestonePage> {
  String get _key => 'milestone:${widget.project}:${widget.milestone}';
  String get _tab => widget.controller.pageTabs[_key] ?? 'Overview';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final ws = widget.controller.workspace;
      final p = ws?.project(widget.project);
      final m = p?.milestones[widget.milestone];
      if (ws == null || p == null || m == null) {
        return Center(
          child: TText('${widget.project} ${widget.milestone} is not in the workspace', kind: TextKind.dim),
        );
      }
      final commands = ShellCommands.of(context);
      final writable = ws.info.writable;
      final name = m.title.startsWith('${m.id} ') ? m.title.substring(m.id.length + 1) : m.title;
      final date = m.note.string('target_date');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TickityThemeTokens.s6,
              TickityThemeTokens.s4,
              TickityThemeTokens.s6,
              TickityThemeTokens.s3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: TText(m.title, kind: TextKind.title)),
                    TPillTabs(
                      tabs: const [TTab('Overview'), TTab('Issues')],
                      selected: _tab == 'Issues' ? 1 : 0,
                      onSelect: (k) =>
                          setState(() => widget.controller.pageTabs[_key] = k == 1 ? 'Issues' : 'Overview'),
                    ),
                  ],
                ),
                const SizedBox(height: TickityThemeTokens.s2),
                // The milestone's facts at the left (they wrap when the page is narrow); the AI buttons at the right.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: TickityThemeTokens.s2,
                        runSpacing: TickityThemeTokens.s2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ValueButton(
                            key: const ValueKey('milestone-status'),
                            label: m.status ?? 'No status',
                            leading: StatusIcon(milestoneGlyphFor(m.status)),
                            onTap: writable ? () => commands?.pick(milestoneStatusSpec(widget.controller, p, m)) : null,
                          ),
                          ValueButton(
                            key: const ValueKey('milestone-target'),
                            label: date == null ? 'Set target date' : 'Target $date',
                            faint: date == null,
                            onTap: writable
                                ? () => commands?.pick(
                                    dateSpec(
                                      title: 'Target date · ${m.id}',
                                      current: date,
                                      apply: (d) =>
                                          widget.controller.apply(SetMilestoneProperty(p.id, m.id, 'target_date', d)),
                                    ),
                                  )
                                : null,
                          ),
                          ValueButton(
                            key: const ValueKey('milestone-rename'),
                            label: 'Rename',
                            faint: true,
                            onTap: writable
                                ? () => commands?.pick(
                                    nameSpec(
                                      title: 'Rename ${m.id}',
                                      current: name,
                                      apply: (n) => widget.controller.apply(RenameMilestone(p.id, m.id, n)),
                                    ),
                                  )
                                : null,
                          ),
                          GestureDetector(
                            onTap: () => widget.nav.go(ProjectTarget(p.id)),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: TText('${p.id} ${p.title}', kind: TextKind.small),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TickityThemeTokens.s4),
                    AiPromptButton(
                      title: m.title,
                      kind: PromptKind.draft,
                      build: () => milestoneDraftPrompt(ws, p, m, root: widget.controller.root),
                    ),
                    const SizedBox(width: TickityThemeTokens.s2),
                    AiPromptButton(
                      title: m.title,
                      build: () => milestonePrompt(ws, p, m, root: widget.controller.root),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const TDivider(),
          Expanded(
            child: _tab == 'Issues'
                ? IssueList(
                    controller: widget.controller,
                    nav: widget.nav,
                    viewKey: _key,
                    query: IssueQuery(project: p.id, milestone: m.id),
                  )
                : _overview(ws, p, m),
          ),
        ],
      );
    },
  );

  /// Progress, then the milestone's note (Goal, exit criteria, the issues embed, Summary), editable in place.
  Widget _overview(Workspace ws, Project p, Milestone m) => Column(
    key: const ValueKey('milestone-overview'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(TickityThemeTokens.s6, TickityThemeTokens.s4, TickityThemeTokens.s6, 0),
        child: _Progress(milestoneProgress(ws, p, m.id)),
      ),
      Expanded(
        child: DocEditor(
          key: ValueKey('milestone-doc-${m.note.path}'),
          controller: widget.controller,
          nav: widget.nav,
          path: m.note.path,
          showTitle: false,
        ),
      ),
    ],
  );
}

class _Progress extends StatelessWidget {
  const _Progress(this.p);
  final ({int done, int inReview, int total, int left}) p;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final total = p.total == 0 ? 1 : p.total;
    final rest = p.total - p.done - p.inReview;
    final pct = ((p.done + p.inReview) * 100 / total).round();
    return Column(
      key: const ValueKey('milestone-progress'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          child: SizedBox(
            height: 6,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (p.done > 0)
                  Expanded(
                    flex: p.done,
                    child: ColoredBox(color: t.success),
                  ),
                if (p.inReview > 0)
                  Expanded(
                    flex: p.inReview,
                    child: ColoredBox(color: t.info),
                  ),
                if (rest > 0 || p.total == 0)
                  Expanded(
                    flex: rest > 0 ? rest : 1,
                    child: ColoredBox(color: t.raised),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TickityThemeTokens.s2),
        TText(
          '$pct% · ${p.done} Done · ${p.inReview} In Review · of ${p.total}${p.left > 0 ? ' (${p.left} canceled not counted)' : ''}',
          kind: TextKind.small,
        ),
      ],
    );
  }
}
