import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'embeds.dart';
import 'issue_list.dart';
import 'issue_query.dart';
import 'markdown_view.dart';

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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TickityThemeTokens.s6,
              TickityThemeTokens.s5,
              TickityThemeTokens.s6,
              TickityThemeTokens.s3,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: TText(m.title, kind: TextKind.title)),
                      const SizedBox(width: TickityThemeTokens.s4),
                      if (m.status != null) TChip(m.status!),
                      if (m.note.string('target_date') case final d?) ...[
                        const SizedBox(width: TickityThemeTokens.s3),
                        TText('target $d', kind: TextKind.small),
                      ],
                    ],
                  ),
                ),
                for (final tab in const ['Overview', 'Issues'])
                  TButton(
                    tab,
                    key: ValueKey('tab-$tab'),
                    kind: tab == _tab ? ButtonKind.primary : ButtonKind.ghost,
                    onPressed: () => setState(() => widget.controller.pageTabs[_key] = tab),
                  ),
              ],
            ),
          ),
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

  Widget _overview(Workspace ws, Project p, Milestone m) {
    final body = noteBody(m.note);
    return ListView(
      key: const ValueKey('milestone-overview'),
      padding: const EdgeInsets.fromLTRB(
        TickityThemeTokens.s6,
        TickityThemeTokens.s3,
        TickityThemeTokens.s6,
        TickityThemeTokens.s6,
      ),
      children: [
        GestureDetector(
          onTap: () => widget.nav.go(ProjectTarget(p.id)),
          child: TText('${p.id} ${p.title}', kind: TextKind.small),
        ),
        const SizedBox(height: TickityThemeTokens.s4),
        _Progress(milestoneProgress(ws, p, m.id)),
        const SizedBox(height: TickityThemeTokens.s3),
        MarkdownView(
          body,
          embed: boardEmbeds(widget.controller, widget.nav, fromPath: m.note.path),
          linkable: (t) => ws.index.resolveIssue(t, p.teamKey, fromPath: m.note.path) != null,
          onLink: (t) {
            final i = ws.index.resolveIssue(t, p.teamKey, fromPath: m.note.path);
            if (i != null) widget.nav.go(IssueTarget(i.id));
          },
        ),
      ],
    );
  }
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
