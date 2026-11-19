import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompt_dialog.dart';
import '../ai/prompts.dart';
import '../common/markdown/markdown_view.dart';
import '../common/markdown/prose_section.dart';
import '../common/markdown/prose_style.dart';
import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../document_editor/document_editor.dart' show documentWidth;
import '../document_editor/embeds.dart';
import '../document_editor/link_preview.dart';
import '../issues/issue_list.dart';
import '../issues/issue_query.dart';
import '../mermaid_viewer/mermaid_diagram.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import '../shell/shell_scope.dart';
import 'milestone_rules.dart';
import 'status_glyphs.dart';

part 'milestone_overview.dart';

/// A milestone's page (UX-11), laid out as its project's: the title with where it is under it, and at the right its
/// progress, its status (which follows from its issues, so it is shown, not set) and its target date. Then tabs:
/// **Overview** is its Description and Additional notes, each edited in place; **Issues** the filterable list or
/// board. Where its file is sits at the bottom. The tab shown is kept per milestone.
class MilestonePage extends StatefulWidget {
  /// Creates the page.
  const MilestonePage({
    super.key,
    required this.repository,
    required this.nav,
    required this.project,
    required this.milestone,
  });

  /// The workspace.
  final WorkspaceRepository repository;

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
  WorkspaceRepository get repository => widget.repository;
  Nav get nav => widget.nav;

  String get _key => 'milestone:${widget.project}:${widget.milestone}';

  /// As a project's page, it opens on its issues.
  bool get _overview => nav.memory.pageTabs[_key] == 'Overview';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final ws = repository.workspace;
      final p = ws?.project(widget.project);
      final m = p?.milestones[widget.milestone];
      if (ws == null || p == null || m == null) {
        return Center(
          child: TText('${widget.project} ${widget.milestone} is not in the workspace', kind: TextKind.dim),
        );
      }
      final commands = ShellCommands.of(context);
      final writable = ws.info.writable;
      final issues = ws.issues.values.where((i) => i.projectId == p.id && i.milestone == m.id).length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, ws, p, m),
          TTabBar(
            tabs: [
              const TTab('Overview'),
              TTab('Issues', count: issues),
            ],
            selected: _overview ? 0 : 1,
            onSelect: (k) => setState(() => nav.memory.pageTabs[_key] = k == 0 ? 'Overview' : 'Issues'),
            trailing: Padding(
              padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
              child: _overview
                  ? AiPromptButton(
                      title: m.title,
                      kind: PromptKind.draft,
                      build: () => milestoneDraftPrompt(ws, p, m, root: repository.root),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AiPromptButton(
                          title: m.title,
                          build: () => milestonePrompt(ws, p, m, root: repository.root),
                        ),
                        const SizedBox(width: ThemeTokens.s3),
                        TButton(
                          'New issue',
                          kind: ButtonKind.primary,
                          shortcut: 'C',
                          onPressed: writable ? commands?.newIssue : null,
                        ),
                      ],
                    ),
            ),
          ),
          Expanded(
            child: _overview
                ? _Overview(repository: repository, nav: nav, milestone: m)
                : IssueList(
                    key: ValueKey('issues-${p.id}-${m.id}'),
                    repository: repository,
                    nav: nav,
                    viewKey: _key,
                    query: IssueQuery(project: p.id, milestone: m.id),
                  ),
          ),
          PathBar(
            path: m.note.path,
            crumbs: [
              (label: ws.pod(p.podKey)?.name ?? p.podKey, onTap: null),
              (label: 'Projects', onTap: () => nav.go(PodProjectsTarget(p.podKey))),
              (label: '${p.id} ${p.title}', onTap: () => nav.go(ProjectTarget(p.id))),
              (label: m.title, onTap: null),
            ],
            onCopyPath: () => repository.copyPath(m.note.path),
          ),
        ],
      );
    },
  );

  /// The top of the page, as a project's: the title and where it is at the left; progress, then status over the
  /// target date, at the right.
  Widget _header(BuildContext context, Workspace ws, Project p, Milestone m) {
    final t = TickifyTheme.of(context);
    final commands = ShellCommands.of(context);
    final writable = ws.info.writable;
    final status = milestoneStatus(ws, p, m.id);
    final progress = milestoneProgress(ws, p, m.id);
    final date = m.note.string('target_date');
    final late = milestoneOverdue(date, status, repository.clock.today());
    final title = NoteTitle(m.title, maxLines: 2);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5 + 4, ThemeTokens.s6, ThemeTokens.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A click on the name renames it, as an issue's title.
                if (writable)
                  MouseRegion(
                    cursor: SystemMouseCursors.text,
                    child: GestureDetector(
                      key: const ValueKey('milestone-rename'),
                      onTap: () => commands?.pick(
                        nameSpec(
                          title: 'Rename ${m.id}',
                          current: milestoneName(m),
                          apply: (n) => repository.apply(RenameMilestone(p.id, m.id, n)),
                        ),
                      ),
                      child: title,
                    ),
                  )
                else
                  title,
                const SizedBox(height: ThemeTokens.s1),
                Row(
                  children: [
                    TText('${ws.pod(p.podKey)?.name ?? p.podKey} · ', kind: TextKind.dim),
                    Flexible(
                      child: _ProjectLink(
                        key: const ValueKey('milestone-project'),
                        label: '${p.id} ${p.title}',
                        onTap: () => nav.go(ProjectTarget(p.id)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (progress.total > 0) ...[
            const SizedBox(width: ThemeTokens.s5),
            TProgress(progress.done / progress.total, width: 80),
            const SizedBox(width: ThemeTokens.s3),
            TText(
              '${progress.done}/${progress.total} done',
              key: const ValueKey('milestone-progress'),
              kind: TextKind.dim,
            ),
          ],
          Container(
            width: 1,
            height: 44,
            margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s5),
            color: t.border,
          ),
          Column(
            key: const ValueKey('milestone-facts'),
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Not a button: a milestone's status follows from its issues.
              ValueButton(
                key: const ValueKey('milestone-status'),
                label: status,
                leading: StatusIcon(milestoneGlyphFor(status)),
                onTap: null,
              ),
              const SizedBox(height: ThemeTokens.s1),
              ValueButton(
                key: const ValueKey('milestone-target'),
                label: date == null ? 'Set target date' : 'Target $date',
                faint: date == null,
                color: late ? t.warning : null,
                onTap: writable
                    ? () => commands?.pick(
                        dateSpec(
                          title: 'Target date · ${m.id}',
                          current: date,
                          apply: (d) => repository.apply(SetMilestoneProperty(p.id, m.id, 'target_date', d)),
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The milestone's project, in the line under the title: a click goes to it.
class _ProjectLink extends StatefulWidget {
  const _ProjectLink({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_ProjectLink> createState() => _ProjectLinkState();
}

class _ProjectLinkState extends State<_ProjectLink> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: TText(widget.label, kind: TextKind.dim, color: _hover ? t.text : null),
      ),
    );
  }
}
