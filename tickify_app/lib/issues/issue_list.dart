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
  });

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

  /// Whether the bar has the state filters (Ready, Blocked, Claimed, Show closed, Waiting on me). Views that are a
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

  void _click(String id) => _vm.click(id, shift: HardwareKeyboard.instance.isShiftPressed);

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
              me: ws.teams.values.firstOrNull?.lead,
              onChanged: _vm.setQuery,
              shown: _vm.shown,
              selected: selection.marked.length,
              onClearSelection: selection.clearMarks,
            ),
            const TDivider(),
            ?widget.header,
            if (!q.board) _ColumnHeads(showCreated: widget.showCreated),
            if (q.board)
              Expanded(
                child: BoardView(
                  ws: ws,
                  columns: boardColumns(ws, q, DateTime.now()),
                  selected: selection.current,
                  checked: selection.marked,
                  onSelect: _click,
                  onOpen: (id) => widget.nav.go(IssueTarget(id)),
                  onDrop: ws.info.writable
                      ? (id, status) => widget.repository.apply(SetProperty(id, 'status', status))
                      : null,
                ),
              )
            else
              Expanded(
                child: rows.isEmpty
                    ? widget.empty ?? _EmptyIssues(filtered: q.ready || q.blocked || q.claimed || q.waitingOn != null)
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
                            onOpen: () => widget.nav.go(IssueTarget(r.issue.id)),
                            showCreated: widget.showCreated,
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
    required this.me,
    required this.onChanged,
    required this.shown,
    this.selected = 0,
    this.onClearSelection,
  });
  final IssueQuery query;
  final bool filters;
  final String? me;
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
      child: Row(
        children: [
          // Finding an issue by ID or title is the search bar's (⌘K) job; this bar narrows by state.
          // The toggles scroll sideways when the list is narrow (a peek panel open, a small window).
          if (!filters)
            const Spacer()
          else
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    toggle('Ready', query.ready, () => query.copyWith(ready: !query.ready)),
                    toggle('Blocked', query.blocked, () => query.copyWith(blocked: !query.blocked)),
                    toggle('Claimed', query.claimed, () => query.copyWith(claimed: !query.claimed)),
                    toggle('Show closed', !query.hideClosed, () => query.copyWith(hideClosed: !query.hideClosed)),
                    if (me != null)
                      toggle(
                        'Waiting on me',
                        query.waitingOn == me,
                        () =>
                            query.waitingOn == me ? query.copyWith(clearWaiting: true) : query.copyWith(waitingOn: me),
                      ),
                  ],
                ),
              ),
            ),
          if (selected > 0) ...[
            TButton(
              '$selected selected',
              key: const ValueKey('selection-count'),
              kind: ButtonKind.primary,
              shortcut: 'esc',
              onPressed: onClearSelection,
            ),
            const SizedBox(width: ThemeTokens.s3),
          ],
          TText('$shown ${shown == 1 ? 'issue' : 'issues'}', kind: TextKind.small),
          const SizedBox(width: ThemeTokens.s4),
          if (!query.board) ...[
            TDropdown<GroupBy>(
              key: const ValueKey('group-by'),
              label: 'Group',
              options: [for (final g in GroupBy.values) (g, groupLabel(g))],
              value: query.groupBy,
              onSelect: (g) => onChanged(query.copyWith(groupBy: g)),
            ),
            const SizedBox(width: ThemeTokens.s3),
          ],
          TSegmented(
            options: const ['List', 'Board'],
            selected: query.board ? 1 : 0,
            onSelect: (k) => onChanged(query.copyWith(board: k == 1)),
          ),
        ],
      ),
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
          TText(g.label, kind: TextKind.heading),
          const SizedBox(width: ThemeTokens.s3),
          TText('${g.count}', kind: TextKind.small),
        ],
      ),
    );
  }
}

/// One issue row in the PRD layout: priority, ID, status, title, labels, milestone, criteria progress and markers.
class IssueRowView extends StatelessWidget {
  /// Creates a row.
  const IssueRowView({
    super.key,
    required this.ws,
    required this.issue,
    required this.selected,
    this.checked = false,
    this.onTap,
    this.onOpen,
    this.showCreated = false,
  });

  /// Whether it shows its creation date.
  final bool showCreated;

  /// Whether it is in the multi-selection (X).
  final bool checked;

  /// The workspace (for readiness and blockers).
  final Workspace ws;

  /// The issue.
  final Issue issue;

  /// Whether it is selected.
  final bool selected;

  /// Click.
  final VoidCallback? onTap;

  /// Double click.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final i = issue;
    final crit = i.note.criteria;
    final done = crit.where((c) => c.checked).length;
    final blocked = isBlocked(ws, i);
    final claimed = i.claim != null;
    // Select on pointer down so a click doesn't wait out the double-click timeout.
    return Listener(
      onPointerDown: (_) => onTap?.call(),
      child: GestureDetector(
        onDoubleTap: onOpen,
        child: Container(
          key: ValueKey('row-${i.id}'),
          decoration: BoxDecoration(
            color: selected || checked ? t.selected : null,
            border: Border(left: BorderSide(color: checked ? t.accent : const Color(0x00000000), width: 3)),
          ),
          padding: const EdgeInsets.only(left: ThemeTokens.s6 - 3, right: ThemeTokens.s6),
          child: Row(
            children: [
              if (checked) ...[TText('✓', color: t.accent), const SizedBox(width: ThemeTokens.s2)],
              PriorityIcon(i.priority),
              const SizedBox(width: ThemeTokens.s3),
              SizedBox(width: 72, child: TText(i.id, kind: TextKind.mono)),
              StatusIcon(i.status),
              const SizedBox(width: ThemeTokens.s3),
              if (i.type == IssueType.epic) ...[const TChip('epic'), const SizedBox(width: ThemeTokens.s2)],
              Expanded(child: TText(i.title)),
              for (final l in i.labels.take(3)) ...[const SizedBox(width: ThemeTokens.s2), TChip(l)],
              if (blocked) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('blocked', kind: TextKind.small, color: t.danger),
              ],
              if (i.waitingOn.isNotEmpty) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('waiting', kind: TextKind.small, color: t.warning),
              ],
              if (claimed) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('● ${i.claim!.by.split('/').first}', kind: TextKind.small, color: t.accent),
              ],
              SizedBox(
                width: _milestoneWidth,
                child: TText(i.milestone ?? '', kind: TextKind.small),
              ),
              SizedBox(
                width: _criteriaWidth,
                child: TText(crit.isEmpty ? '' : '$done/${crit.length}', kind: TextKind.small),
              ),
              if (showCreated)
                SizedBox(
                  key: ValueKey('created-${i.id}'),
                  width: _createdWidth,
                  child: Text(
                    shortDate(parseDate(i.note.string('created')), DateTime.now()) ?? '',
                    textAlign: TextAlign.right,
                    style: t.small.copyWith(color: t.textFaint, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

const _milestoneWidth = 72.0, _criteriaWidth = 60.0, _createdWidth = 92.0;

/// The column headings over a list of issues, lined up with [IssueRowView]'s columns.
class _ColumnHeads extends StatelessWidget {
  const _ColumnHeads({required this.showCreated});
  final bool showCreated;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final style = t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500);
    return Container(
      key: const ValueKey('issue-columns'),
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14 + ThemeTokens.s3),
          SizedBox(width: 72, child: Text('ID', style: style)),
          const SizedBox(width: 14 + ThemeTokens.s3),
          Expanded(child: Text('Title', style: style)),
          SizedBox(
            width: _milestoneWidth,
            child: Text('Milestone', style: style),
          ),
          SizedBox(
            width: _criteriaWidth,
            child: Text('Criteria', style: style),
          ),
          if (showCreated)
            SizedBox(
              width: _createdWidth,
              child: Text('Created', textAlign: TextAlign.right, style: style),
            ),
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
    final hidden = hiding ? query : query.copyWith(hideClosed: true, triageStatusOnly: query.triageTeam != null);
    final kept = {
      for (final r in listRows(ws, hidden.copyWith(groupBy: GroupBy.none), DateTime.now()))
        if (r is IssueRow) r.issue.id,
    };
    final counts = <String, int>{};
    for (final r in listRows(ws, everything, DateTime.now())) {
      if (r is IssueRow && !kept.contains(r.issue.id)) counts[r.issue.status] = (counts[r.issue.status] ?? 0) + 1;
    }
    if (counts.isEmpty) return const SizedBox.shrink();
    final teamKey = query.triageTeam ?? ws.project(query.project ?? '')?.teamKey;
    final order = {...?ws.team(teamKey ?? '')?.statuses, ...counts.keys};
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
