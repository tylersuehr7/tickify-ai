import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/dates.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'board.dart';
import 'empty_scene.dart';
import 'issue_page.dart';
import 'issue_query.dart';
import 'page_header.dart';
import 'shell_scope.dart';

/// A list of issues (PRD UX-2, UX-4): a filter bar, then groups in work order. J/K move the selection, Enter opens.
/// The scroll position is kept per [viewKey] across reloads.
class IssueList extends StatefulWidget {
  /// Creates a list.
  const IssueList({
    super.key,
    required this.controller,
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

  /// App state.
  final WorkspaceController controller;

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
  // A list starts without its closed (Done, Canceled) issues; the footer says how many and shows them.
  late IssueQuery _q = _start();

  /// The view's last options (or the query without closed issues); without the filter chips, none of their filters.
  IssueQuery _start() {
    final q = widget.controller.viewOptions[widget.viewKey] ?? widget.query.copyWith(hideClosed: true);
    if (widget.filters) return q;
    return q.copyWith(ready: false, blocked: false, claimed: false, clearWaiting: true);
  }

  late final _scroll = ScrollController(initialScrollOffset: widget.controller.scrollOffsets[widget.viewKey] ?? 0);
  ShellScope? _scope;

  /// Whether the peek panel shows the selected issue beside the list (UX-6).
  bool _peek = false;

  @override
  void initState() {
    super.initState();
    widget.controller.debugActiveScroll = _scroll;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ShellScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.keys.value = _onKey);
  }

  @override
  void dispose() {
    widget.controller.scrollOffsets[widget.viewKey] = _scroll.hasClients ? _scroll.offset : 0;
    if (_scope?.keys.value == _onKey) _scope?.keys.value = null;
    _scroll.dispose();
    super.dispose();
  }

  void _setQuery(IssueQuery q) {
    setState(() => _q = q);
    widget.controller.setViewOptions(widget.viewKey, q);
  }

  List<ListRow> _rows() {
    final ws = widget.controller.workspace;
    return ws == null ? const [] : listRows(ws, _q, DateTime.now());
  }

  KeyEventResult _onKey(LogicalKeyboardKey key) {
    final rows = _rows();
    final ids = [
      for (final r in rows)
        if (r is IssueRow) r.issue.id,
    ];
    final c = widget.controller;
    if (key == LogicalKeyboardKey.escape && c.selection.isNotEmpty) {
      c.clearSelection();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _peek) {
      setState(() => _peek = false);
      return KeyEventResult.handled;
    }
    if (ids.isEmpty) return KeyEventResult.ignored;
    final current = ids.indexOf(c.selectedIssue ?? '');
    final hw = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.keyX && current >= 0) {
      hw.isShiftPressed ? c.selectRange(ids, ids[current]) : c.toggleSelected(ids[current]);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA && hw.isMetaPressed) {
      c.selectAll(ids);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.arrowDown) {
      _selectAndReveal(ids[(current + 1).clamp(0, ids.length - 1)], rows);
    } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
      _selectAndReveal(ids[(current - 1).clamp(0, ids.length - 1)], rows);
    } else if (key == LogicalKeyboardKey.space && current >= 0) {
      setState(() => _peek = !_peek);
    } else if (key == LogicalKeyboardKey.enter && current >= 0) {
      widget.nav.go(IssueTarget(ids[current]));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// A click moves the cursor; with Shift it also selects the range from the anchor.
  void _click(String id, List<ListRow> rows) {
    if (HardwareKeyboard.instance.isShiftPressed) {
      widget.controller.selectRange([
        for (final r in rows)
          if (r is IssueRow) r.issue.id,
      ], id);
    }
    widget.controller.select(id);
  }

  void _selectAndReveal(String id, List<ListRow> rows) {
    widget.controller.select(id);
    final index = rows.indexWhere((r) => r is IssueRow && r.issue.id == id);
    if (!_scroll.hasClients || index < 0) return;
    final top = index * TickityThemeTokens.rowHeight, view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + TickityThemeTokens.rowHeight > _scroll.offset + view) {
      _scroll.jumpTo(top + TickityThemeTokens.rowHeight - view);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ws = widget.controller.workspace;
        if (ws == null) return const SizedBox.shrink();
        final rows = _rows();
        final me = ws.teams.values.firstOrNull?.lead;
        final list = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.title != null)
              PageHeader(
                title: widget.title!,
                subtitle: widget.subtitle?.call(rows.whereType<IssueRow>().length),
                actions: widget.actions,
              ),
            _FilterBar(
              query: _q,
              filters: widget.filters,
              me: me,
              onChanged: _setQuery,
              shown: rows.whereType<IssueRow>().length,
              selected: widget.controller.selection.length,
              onClearSelection: widget.controller.clearSelection,
            ),
            const TDivider(),
            ?widget.header,
            if (!_q.board) _ColumnHeads(showCreated: widget.showCreated),
            if (_q.board)
              Expanded(
                child: BoardView(
                  ws: ws,
                  columns: boardColumns(ws, _q, DateTime.now()),
                  selected: widget.controller.selectedIssue,
                  checked: widget.controller.selection,
                  onSelect: (id) => _click(id, rows),
                  onOpen: (id) => widget.nav.go(IssueTarget(id)),
                  onDrop: ws.info.writable
                      ? (id, status) => widget.controller.apply(SetProperty(id, 'status', status))
                      : null,
                ),
              )
            else
              Expanded(
                child: rows.isEmpty
                    ? widget.empty ??
                          (_q.ready || _q.blocked || _q.claimed || _q.waitingOn != null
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
                                ))
                    : ListView.builder(
                        controller: _scroll,
                        itemExtent: TickityThemeTokens.rowHeight,
                        itemCount: rows.length,
                        itemBuilder: (context, k) => switch (rows[k]) {
                          final GroupRow g => _GroupHeader(g),
                          final IssueRow r => IssueRowView(
                            ws: ws,
                            issue: r.issue,
                            selected: r.issue.id == widget.controller.selectedIssue,
                            checked: widget.controller.selection.contains(r.issue.id),
                            onTap: () => _click(r.issue.id, rows),
                            onOpen: () => widget.nav.go(IssueTarget(r.issue.id)),
                            showCreated: widget.showCreated,
                          ),
                        },
                      ),
              ),
            if (!_q.board)
              _HiddenFooter(
                ws: ws,
                query: _q,
                // Show everything the list leaves out; or go back to leaving it out.
                onToggle: () => _setQuery(
                  _q.hideClosed || _q.triageStatusOnly
                      ? _q.copyWith(hideClosed: false, triageStatusOnly: false)
                      : _q.copyWith(hideClosed: true, triageStatusOnly: widget.query.triageStatusOnly),
                ),
              ),
          ],
        );
        final peek = _peek ? widget.controller.selectedIssue : null;
        if (peek == null || ws.issue(peek) == null) return list;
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
                controller: widget.controller,
                nav: widget.nav,
                id: peek,
                peek: true,
                onClose: () => setState(() => _peek = false),
              ),
            ),
          ],
        );
      },
    );
  }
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
      padding: const EdgeInsets.only(right: TickityThemeTokens.s2),
      child: TFilterChip(key: ValueKey('filter-$label'), label: label, active: on, onTap: () => onChanged(next())),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6, vertical: TickityThemeTokens.s3),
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
            const SizedBox(width: TickityThemeTokens.s3),
          ],
          TText('$shown ${shown == 1 ? 'issue' : 'issues'}', kind: TextKind.small),
          const SizedBox(width: TickityThemeTokens.s4),
          if (!query.board) ...[
            TDropdown<GroupBy>(
              key: const ValueKey('group-by'),
              label: 'Group',
              options: [for (final g in GroupBy.values) (g, groupLabel(g))],
              value: query.groupBy,
              onSelect: (g) => onChanged(query.copyWith(groupBy: g)),
            ),
            const SizedBox(width: TickityThemeTokens.s3),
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
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6),
      child: Row(
        children: [
          if (g.status != null) ...[StatusIcon(g.status!), const SizedBox(width: TickityThemeTokens.s3)],
          TText(g.label, kind: TextKind.heading),
          const SizedBox(width: TickityThemeTokens.s3),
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
          padding: const EdgeInsets.only(left: TickityThemeTokens.s6 - 3, right: TickityThemeTokens.s6),
          child: Row(
            children: [
              if (checked) ...[TText('✓', color: t.accent), const SizedBox(width: TickityThemeTokens.s2)],
              PriorityIcon(i.priority),
              const SizedBox(width: TickityThemeTokens.s3),
              SizedBox(width: 72, child: TText(i.id, kind: TextKind.mono)),
              StatusIcon(i.status),
              const SizedBox(width: TickityThemeTokens.s3),
              if (i.type == IssueType.epic) ...[const TChip('epic'), const SizedBox(width: TickityThemeTokens.s2)],
              Expanded(child: TText(i.title)),
              for (final l in i.labels.take(3)) ...[const SizedBox(width: TickityThemeTokens.s2), TChip(l)],
              if (blocked) ...[
                const SizedBox(width: TickityThemeTokens.s3),
                TText('blocked', kind: TextKind.small, color: t.danger),
              ],
              if (i.waitingOn.isNotEmpty) ...[
                const SizedBox(width: TickityThemeTokens.s3),
                TText('waiting', kind: TextKind.small, color: t.warning),
              ],
              if (claimed) ...[
                const SizedBox(width: TickityThemeTokens.s3),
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
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14 + TickityThemeTokens.s3),
          SizedBox(width: 72, child: Text('ID', style: style)),
          const SizedBox(width: 14 + TickityThemeTokens.s3),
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
      padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s3),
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
