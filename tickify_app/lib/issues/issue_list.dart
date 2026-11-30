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
    this.header,
    this.showCreated = false,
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

  /// A row between the filter bar and the issues (Triage's quick add).
  final Widget? header;

  /// Whether rows show when each issue was created (Triage).
  final bool showCreated;

  /// The line under [title], from the number of issues shown ("Orbit · 4 issues").
  final String Function(int shown)? subtitle;

  /// Buttons at the right of the title.
  final List<Widget> actions;

  /// What an empty list shows (an issues scene when null).
  final Widget? empty;

  /// Whether the bar has the state filters (Ready, Blocked, Claimed, Show closed, Waiting on Human). Views that are a
  /// filter already (Triage, Needs attention) leave them out.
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) {
        final ws = widget.repository.workspace;
        if (ws == null) return const SizedBox.shrink();
        final q = _vm.current, rows = _vm.rows, selection = widget.nav.selection;
        // Nothing at all to list: no filters or headings, only what an empty list says (and the header, Triage's
        // quick add, that makes one).
        if (!_vm.hasAny) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.title != null) ...[
                PageHeader(title: widget.title!, subtitle: widget.subtitle?.call(0), actions: widget.actions),
                const TDivider(),
              ],
              ?widget.header,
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
              selected: selection.marked.length,
              onClearSelection: selection.clearMarks,
            ),
            ?widget.header,
            if (!q.board) _ColumnHeads(showCreated: widget.showCreated, showPod: widget.showPod),
            if (q.board)
              Expanded(
                child: BoardView(
                  ws: ws,
                  columns: boardColumns(ws, q, DateTime.now()),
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
                    ? widget.empty ?? _EmptyIssues(filtered: q.ready || q.blocked || q.claimed || q.waiting)
                    : ListView.builder(
                        controller: _vm.scroll,
                        itemExtent: ThemeTokens.rowHeight,
                        itemCount: rows.length,
                        itemBuilder: (context, k) => switch (rows[k]) {
                          final GroupRow g => _GroupHeader(g),
                          final IssueRow r => IssueRowView(
                            ws: ws,
                            issue: r.issue,
                            selected: r.issue.id == selection.current,
                            checked: selection.marked.contains(r.issue.id),
                            onTap: () => _click(r.issue.id),
                            onOpen: () => _open(r.issue.id),
                            showCreated: widget.showCreated,
                            showPod: widget.showPod,
                          ),
                        },
                      ),
              ),
            if (!q.board) _HiddenFooter(ws: ws, query: q, onToggle: _vm.toggleHidden),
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

/// No issues to show: because filters hide them all, or because there are none.
class _EmptyIssues extends StatelessWidget {
  const _EmptyIssues({required this.filtered});
  final bool filtered;

  @override
  Widget build(BuildContext context) => filtered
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
    this.selected = 0,
    this.onClearSelection,
  });
  final IssueQuery query;
  final bool filters, byPod;
  final ValueChanged<IssueQuery> onChanged;
  final int shown;
  final int selected;
  final VoidCallback? onClearSelection;

  @override
  Widget build(BuildContext context) {
    Widget toggle(String label, bool on, IssueQuery Function() next) => Padding(
      padding: const EdgeInsets.only(right: ThemeTokens.s2),
      child: TFilterChip(key: ValueKey('filter-$label'), label: label, active: on, onTap: () => onChanged(next())),
    );
    // Finding an issue by ID or title is the search bar's (⌘K) job; this bar narrows by state.
    return ListToolbar(
      filters: filters
          ? [
              toggle('Ready', query.ready, () => query.copyWith(ready: !query.ready)),
              toggle('Blocked', query.blocked, () => query.copyWith(blocked: !query.blocked)),
              toggle('Claimed', query.claimed, () => query.copyWith(claimed: !query.claimed)),
              toggle('Show closed', !query.hideClosed, () => query.copyWith(hideClosed: !query.hideClosed)),
              toggle('Waiting on Human', query.waiting, () => query.copyWith(waiting: !query.waiting)),
            ]
          : null,
      count: '$shown ${shown == 1 ? 'issue' : 'issues'}',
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
                if (g != GroupBy.pod || byPod) (g, groupLabel(g)),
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

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.g);
  final GroupRow g;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      color: t.surface,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
      child: Row(
        children: [
          if (g.status != null) ...[StatusIcon(g.status!), const SizedBox(width: ThemeTokens.s3)],
          if (g.pod != null) ...[
            PodMark(name: g.label, podKey: g.pod!, size: 14),
            const SizedBox(width: ThemeTokens.s3),
          ],
          TText(g.label, kind: TextKind.heading),
          const SizedBox(width: ThemeTokens.s3),
          TText('${g.count}', kind: TextKind.small),
        ],
      ),
    );
  }
}

/// Under a list: what it leaves out ("3 Done · 1 Canceled not shown", or Triage's issues in other statuses), or that
/// it shows them; a click switches.
class _HiddenFooter extends StatelessWidget {
  const _HiddenFooter({required this.ws, required this.query, required this.onToggle});
  final Workspace ws;
  final IssueQuery query;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    // What the hiding filters leave out: the list as if nothing were hidden, less the list with them on.
    final hiding = query.hideClosed || query.triageStatusOnly;
    final everything = query.copyWith(hideClosed: false, triageStatusOnly: false, groupBy: GroupBy.none);
    final hidden = hiding ? query : query.copyWith(hideClosed: true, triageStatusOnly: query.triagePod != null);
    final kept = {
      for (final r in listRows(ws, hidden.copyWith(groupBy: GroupBy.none), DateTime.now()))
        if (r is IssueRow) r.issue.id,
    };
    final counts = <String, int>{};
    for (final r in listRows(ws, everything, DateTime.now())) {
      if (r is IssueRow && !kept.contains(r.issue.id)) counts[r.issue.status] = (counts[r.issue.status] ?? 0) + 1;
    }
    if (counts.isEmpty) return const SizedBox.shrink();
    final podKey = query.triagePod ?? ws.project(query.project ?? '')?.podKey;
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
