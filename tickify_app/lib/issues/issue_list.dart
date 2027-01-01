import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'board.dart';
import 'issue_list_view_model.dart';
import 'issue_page.dart';
import 'issue_query.dart';
import 'issue_quick_add.dart';
import 'issue_rules.dart';

part 'issue_list_row.dart';

/// A list of issues (PRD UX-2, UX-4): a filter bar, then groups in work order. J/K move the selection, Enter opens.
/// The scroll position is kept per [viewKey] across reloads.
class IssueList extends StatefulWidget {
  /// Creates a list.
  const IssueList({
    super.key,
    required this.repository,
    required this.nav,
    required this.query,
    required this.viewKey,
    this.title,
    this.quickAdd = false,
    this.subtitle,
    this.actions = const [],
    this.empty,
    this.filters = true,
    this.showPod = false,
  });

  /// Whether the list is over several pods: each row carries its pod's mark, and "Pod" is a grouping.
  final bool showPod;

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (Enter opens an issue).
  final Nav nav;

  /// Which issues, how grouped.
  final IssueQuery query;

  /// Identifies the view for its options and scroll position.
  final String viewKey;

  /// A title above the filter bar.
  final String? title;

  /// Whether a "New issue" line sits between the filter bar and the issues: it makes an issue of what [query] is
  /// over (its project and milestone, its pod, or no pod at all).
  final bool quickAdd;

  /// The line under [title], from the number of issues shown ("Orbit · 4 issues").
  final String Function(int shown)? subtitle;

  /// Buttons at the right of the title.
  final List<Widget> actions;

  /// What an empty list shows (an issues scene when null).
  final Widget? empty;

  /// Whether the bar has the state filters (Triage, Ready, Blocked, Claimed, Show closed, Waiting on Human). A view
  /// that is a filter already (Needs attention) leaves them out.
  final bool filters;

  @override
  State<IssueList> createState() => _IssueListState();
}

class _IssueListState extends State<IssueList> {
  late var _vm = _makeModel();
  MainViewKeys? _scope;

  IssueListViewModel _makeModel() => IssueListViewModel(
    repository: widget.repository,
    nav: widget.nav,
    viewKey: widget.viewKey,
    query: widget.query,
    filters: widget.filters,
  );

  @override
  void didUpdateWidget(IssueList old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav || old.viewKey != widget.viewKey) {
      _vm.dispose();
      _vm = _makeModel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.handler.value = _onKey);
  }

  @override
  void dispose() {
    if (_scope?.handler.value == _onKey) _scope?.handler.value = null;
    _vm.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final hw = HardwareKeyboard.instance;
    return _vm.onKey(key, shift: hw.isShiftPressed, meta: hw.isMetaPressed);
  }

  void _click(String id) {
    // A ⌘-click opens the issue in a tab behind this page (once: a double click is two of them).
    if (HardwareKeyboard.instance.isMetaPressed) {
      final target = IssueTarget(id);
      if (!widget.nav.tabs.contains(target)) widget.nav.newTab(target: target, activate: false);
      return;
    }
    _vm.click(id, shift: HardwareKeyboard.instance.isShiftPressed);
  }

  /// A double click opens the issue here (with ⌘ it went to a tab already).
  void _open(String id) {
    if (!HardwareKeyboard.instance.isMetaPressed) widget.nav.go(IssueTarget(id));
  }

  /// The "New issue" line, when the list has one and its project (if it is a project's) is there.
  Widget? _quickAdd(Workspace ws) {
    final q = widget.query;
    final pod = q.project == null ? q.pod ?? noPodKey : ws.project(q.project!)?.podKey;
    if (!widget.quickAdd || pod == null) return null;
    return IssueQuickAdd(
      key: ValueKey('quick-add-${widget.viewKey}'),
      repository: widget.repository,
      pod: pod,
      project: q.project,
      milestone: q.milestone,
      onCreated: _vm.created,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final ws = widget.repository.workspace;
        if (ws == null) return const SizedBox.shrink();
        final q = _vm.current, rows = _vm.rows, selection = widget.nav.selection;
        final now = widget.repository.clock.now();
        final workspaceName = widget.repository.workspaceName;
        final quickAdd = _quickAdd(ws);
        // Sorting Triage is about what has waited longest: its filter shows when each was created.
        final showCreated = q.triage;
        // Nothing at all to list: no filters or headings, only what an empty list says (and the quick add, which
        // makes one).
        if (!_vm.hasAny) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.title != null) ...[
                PageHeader(title: widget.title!, subtitle: widget.subtitle?.call(0), actions: widget.actions),
                const TDivider(),
              ],
              ?quickAdd,
              Expanded(child: widget.empty ?? const _EmptyIssues(filtered: false)),
            ],
          );
        }
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.title != null)
              PageHeader(title: widget.title!, subtitle: widget.subtitle?.call(_vm.shown), actions: widget.actions),
            _FilterBar(
              query: q,
              filters: widget.filters,
              byPod: widget.showPod,
              onChanged: _vm.setQuery,
              shown: _vm.shown,
              counted: widget.subtitle == null,
              triage: _vm.triage,
              selected: selection.marked.length,
              onClearSelection: selection.clearMarks,
            ),
            ?quickAdd,
            if (!q.board) _ColumnHeads(showCreated: showCreated, showPod: widget.showPod),
            if (q.board)
              Expanded(
                child: BoardView(
                  ws: ws,
                  columns: boardColumns(ws, q, now),
                  selected: selection.current,
                  checked: selection.marked,
                  onSelect: _click,
                  onOpen: _open,
                  onDrop: ws.info.writable
                      ? (id, status) => widget.repository.apply(SetProperty(id, 'status', status))
                      : null,
                ),
              )
            else
              Expanded(
                child: rows.isEmpty
                    ? widget.empty ?? _EmptyIssues(filtered: q.filtered, triage: q.triage && _vm.triage == 0)
                    : ListView.builder(
                        controller: _vm.scroll,
                        itemExtent: ThemeTokens.rowHeight,
                        itemCount: rows.length,
                        itemBuilder: (context, k) => switch (rows[k]) {
                          final GroupRow g => _GroupHeader(
                            g,
                            workspaceName: workspaceName,
                            collapsed: _vm.isCollapsed(g.key),
                            onTap: () => _vm.toggleGroup(g.key),
                          ),
                          final IssueRow r => IssueRowView(
                            ws: ws,
                            issue: r.issue,
                            now: now,
                            selected: r.issue.id == selection.current,
                            checked: selection.marked.contains(r.issue.id),
                            onTap: () => _click(r.issue.id),
                            onOpen: () => _open(r.issue.id),
                            showCreated: showCreated,
                            showPod: widget.showPod,
                            workspaceName: workspaceName,
                          ),
                        },
                      ),
              ),
            if (!q.board) _HiddenFooter(ws: ws, query: q, now: now, onToggle: _vm.toggleHidden),
          ],
        );
        final peek = _vm.peeked;
        if (peek == null) return list;
        final t = TickifyTheme.of(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: list),
            Container(
              key: const ValueKey('peek'),
              width: 480,
              decoration: BoxDecoration(
                color: t.surface,
                border: Border(left: BorderSide(color: t.border)),
              ),
              child: IssuePage(
                repository: widget.repository,
                nav: widget.nav,
                id: peek,
                peek: true,
                onClose: () => _vm.setPeek(false),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// No issues to show: because Triage is clear, because filters hide them all, or because there are none.
class _EmptyIssues extends StatelessWidget {
  const _EmptyIssues({required this.filtered, this.triage = false});
  final bool filtered, triage;

  @override
  Widget build(BuildContext context) => triage
      ? const EmptyScene(
          key: ValueKey('triage-empty'),
          kind: SceneKind.triage,
          title: 'Triage is clear',
          message: 'Nothing is waiting to be sorted.',
        )
      : filtered
      ? const EmptyScene(
          key: ValueKey('issues-empty'),
          kind: SceneKind.issues,
          title: 'Nothing matches',
          message: 'No issue fits these filters. Turn one off to see more.',
        )
      : const EmptyScene(
          key: ValueKey('issues-empty'),
          kind: SceneKind.issues,
          title: 'No issues here',
          message: 'Track a piece of work: press C, or use New issue.',
        );
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.query,
    required this.filters,
    required this.onChanged,
    this.byPod = false,
    required this.shown,
    this.counted = true,
    this.triage = 0,
    this.selected = 0,
    this.onClearSelection,
  });

  /// Whether the bar says how many are shown: not under a header whose subtitle already does.
  final bool counted;
  final IssueQuery query;
  final bool filters, byPod;
  final ValueChanged<IssueQuery> onChanged;
  final int shown;
  final int triage;
  final int selected;
  final VoidCallback? onClearSelection;

  @override
  Widget build(BuildContext context) {
    Widget toggle(String label, bool on, IssueQuery Function() next, {int count = 0}) => Padding(
      padding: const EdgeInsets.only(right: ThemeTokens.s2),
      child: TFilterChip(
        key: ValueKey('filter-$label'),
        label: label,
        active: on,
        onTap: () => onChanged(next()),
        // How many are waiting to be sorted (the Triage chip's).
        trailing: count == 0 ? null : '$count',
      ),
    );
    // Finding an issue by ID or title is search's job (⌘K); this bar narrows by state.
    return ListToolbar(
      filters: filters
          ? [
              toggle('Triage', query.triage, () => query.copyWith(triage: !query.triage), count: triage),
              toggle('Ready', query.ready, () => query.copyWith(ready: !query.ready)),
              toggle('Blocked', query.blocked, () => query.copyWith(blocked: !query.blocked)),
              toggle('Claimed', query.claimed, () => query.copyWith(claimed: !query.claimed)),
              toggle('Show closed', !query.hideClosed, () => query.copyWith(hideClosed: !query.hideClosed)),
              toggle('Waiting on Human', query.waiting, () => query.copyWith(waiting: !query.waiting)),
            ]
          : null,
      count: counted ? '$shown ${shown == 1 ? 'issue' : 'issues'}' : null,
      trailing: [
        if (selected > 0)
          TButton(
            '$selected selected',
            key: const ValueKey('selection-count'),
            kind: ButtonKind.primary,
            shortcut: 'esc',
            onPressed: onClearSelection,
          ),
        if (!query.board)
          TDropdown<GroupBy>(
            key: const ValueKey('group-by'),
            label: 'Group',
            options: [
              for (final g in GroupBy.values)
                if ((g != GroupBy.pod && g != GroupBy.place) || byPod) (g, groupLabel(g)),
            ],
            value: query.groupBy,
            onSelect: (g) => onChanged(query.copyWith(groupBy: g)),
          ),
        TSegmented(
          options: const ['List', 'Board'],
          selected: query.board ? 1 : 0,
          onSelect: (k) => onChanged(query.copyWith(board: k == 1)),
        ),
      ],
    );
  }
}

/// A group's heading: its mark, name and count. A click folds the group away, or opens it; a project's, under its
/// pod's, is set in.
class _GroupHeader extends StatefulWidget {
  const _GroupHeader(this.g, {required this.workspaceName, required this.collapsed, required this.onTap});
  final GroupRow g;
  final String workspaceName;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  State<_GroupHeader> createState() => _GroupHeaderState();
}

class _GroupHeaderState extends State<_GroupHeader> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final g = widget.g;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('group-${g.key}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: '${g.label}, ${widget.collapsed ? 'folded' : 'open'}',
          child: Container(
            color: _hover ? Color.alphaBlend(t.hover, t.surface) : t.surface,
            padding: EdgeInsets.only(left: ThemeTokens.s6 + g.depth * ThemeTokens.s6, right: ThemeTokens.s6),
            child: Row(
              children: [
                if (g.status != null) ...[StatusIcon(g.status!), const SizedBox(width: ThemeTokens.s3)],
                if (g.pod == noPodKey) ...[
                  WorkspaceMark(widget.workspaceName, size: 14),
                  const SizedBox(width: ThemeTokens.s3),
                ] else if (g.pod != null) ...[
                  PodMark(name: g.label, podKey: g.pod!, size: 14),
                  const SizedBox(width: ThemeTokens.s3),
                ],
                Flexible(child: TText(g.label, kind: g.depth == 0 ? TextKind.heading : TextKind.body, maxLines: 1)),
                const SizedBox(width: ThemeTokens.s3),
                TText('${g.count}', kind: TextKind.small),
                const SizedBox(width: ThemeTokens.s3),
                AnimatedRotation(
                  turns: widget.collapsed ? -.25 : 0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    duration: ThemeTokens.quick,
                    opacity: _hover || widget.collapsed ? 1 : 0,
                    child: TChevronDown(color: t.textFaint, size: 8),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Under a list: the closed issues it leaves out ("3 Done · 1 Canceled not shown"), or that it shows them; a click
/// switches.
class _HiddenFooter extends StatelessWidget {
  const _HiddenFooter({required this.ws, required this.query, required this.now, required this.onToggle});
  final Workspace ws;
  final IssueQuery query;
  final DateTime now;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final hiding = query.hideClosed;
    final counts = closedCounts(ws, query, now);
    if (counts.isEmpty) return const SizedBox.shrink();
    final podKey = query.pod ?? ws.project(query.project ?? '')?.podKey;
    final order = {...?ws.pod(podKey ?? '')?.statuses, ...counts.keys};
    final what = [
      for (final s in order)
        if (counts[s] case final n?) '$n $s',
    ].join(' · ');
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s3),
      alignment: Alignment.center,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: const ValueKey('closed-footer'),
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: hiding ? '$what not shown · ' : '$what shown · '),
                TextSpan(
                  text: hiding ? 'Show' : 'Hide',
                  style: TextStyle(color: t.accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            style: t.small.copyWith(color: t.textFaint),
          ),
        ),
      ),
    );
  }
}
