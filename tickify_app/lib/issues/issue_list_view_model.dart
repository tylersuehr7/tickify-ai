import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'issue_query.dart';

/// What an issue list does: filter and group its issues, move the cursor and mark rows from the keyboard, peek at
/// the selected issue, and remember its filters and scroll position for the view (PRD UX-2, UX-4, UX-9).
class IssueListViewModel extends ChangeNotifier {
  /// Creates the model for the view [viewKey], starting from [query] (or what the view remembered).
  IssueListViewModel({
    required this.repository,
    required this.nav,
    required this.viewKey,
    required this.query,
    required this.filters,
  }) : _q = _startingQuery(nav, viewKey, query, filters: filters) {
    scroll = ScrollController(initialScrollOffset: nav.memory.scrollOffsets[viewKey] ?? 0);
    nav.memory.debugActiveScroll = scroll;
    repository.addListener(_workspaceChanged);
    nav.selection.addListener(notifyListeners);
  }

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation and selection.
  final Nav nav;

  /// Identifies the view (its remembered filters and scroll position).
  final String viewKey;

  /// The view's own query: what it shows before any filter.
  final IssueQuery query;

  /// Whether the view offers the state filters (Ready, Blocked…).
  final bool filters;

  /// The list's scroll position.
  late final ScrollController scroll;

  IssueQuery _q;

  /// The query as filtered and grouped now.
  IssueQuery get current => _q;

  /// Whether the peek panel shows the selected issue beside the list (UX-6).
  bool peek = false;

  /// The view's last query (or its own, without closed issues); without the filter chips, none of their filters.
  /// Which issues the view is over is the view's to say, whatever it remembered (Settings › Issues changes it).
  static IssueQuery _startingQuery(Nav nav, String viewKey, IssueQuery query, {required bool filters}) {
    final q = (nav.memory.queries[viewKey] ?? query.copyWith(hideClosed: true)).copyWith(
      podIssues: query.podIssues,
      projectIssues: query.projectIssues,
    );
    return filters ? q : q.unfiltered.copyWith(hideClosed: q.hideClosed);
  }

  // The rows are computed once per workspace and query, not on every rebuild (a selection change rebuilds the list).
  List<ListRow>? _rows;
  Workspace? _rowsFor;

  List<ListRow>? _visible;
  int _shown = 0, _triage = 0;

  void _compute() {
    final ws = repository.workspace;
    if (ws == null) return;
    if (_rows == null || _rowsFor != ws) {
      final now = repository.clock.now();
      final all = _rows = listRows(ws, _q, now);
      _rowsFor = ws;
      _visible = null;
      _shown = all.whereType<IssueRow>().length;
      _triage = filters ? triageCount(ws, query, now) : 0;
    }
    _visible ??= visibleRows(_rows!, _collapsed);
  }

  /// The rows to show: group headers and issues, in work order, without what is under a folded group.
  List<ListRow> get rows {
    if (repository.workspace == null) return const [];
    _compute();
    return _visible!;
  }

  /// The IDs of the issues on screen, in order (the keyboard moves through these).
  List<String> get ids => [
    for (final r in rows)
      if (r is IssueRow) r.issue.id,
  ];

  /// How many issues the list has now, folded groups included.
  int get shown {
    if (repository.workspace == null) return 0;
    _compute();
    return _shown;
  }

  /// How many issues of the view are in Triage, whatever is filtered: the Triage chip's count.
  int get triage {
    if (repository.workspace == null) return 0;
    _compute();
    return _triage;
  }

  Set<String> get _collapsed => nav.memory.collapsedGroups[viewKey] ?? const {};

  /// Whether the group with [key] is folded.
  bool isCollapsed(String key) => _collapsed.contains(key);

  /// Folds the group with [key], or opens it. Folding the group the cursor is in leaves the cursor where it was:
  /// the issue is still selected, only not on screen.
  void toggleGroup(String key) {
    final set = nav.memory.collapsedGroups.putIfAbsent(viewKey, () => {});
    set.contains(key) ? set.remove(key) : set.add(key);
    _visible = null; // the rows are the same; only which of them show
    notifyListeners();
  }

  bool? _hasAny;
  Workspace? _hasAnyFor;

  /// Whether the list has any issue at all, with every filter off and closed ones shown: when not, it is bare (no
  /// filter bar or headings, only what an empty list shows), as an empty Milestones or Library tab is.
  bool get hasAny {
    final ws = repository.workspace;
    if (ws == null) return false;
    if (_hasAny == null || _hasAnyFor != ws) {
      _hasAny = hasIssues(ws, _q, repository.clock.now());
      _hasAnyFor = ws;
    }
    return _hasAny!;
  }

  /// The quick add made [id]: the cursor goes to it. When a filter that is on leaves it out of the list, a notice
  /// says so, or the line would seem to have done nothing.
  void created(String id) {
    nav.selection.select(id);
    _compute();
    final listed = _rows?.any((r) => r is IssueRow && r.issue.id == id) ?? false;
    if (!listed) repository.notice.value = Notice('Created $id. The filters here hide it.');
  }

  /// The issue the peek panel shows, if it is open and the selected issue is in the workspace.
  String? get peeked {
    final id = nav.selection.current;
    return peek && id != null && repository.workspace?.issue(id) != null ? id : null;
  }

  void _workspaceChanged() {
    _rows = null;
    notifyListeners();
  }

  /// Changes the filters or grouping, and remembers them for the view.
  void setQuery(IssueQuery q) {
    _q = q;
    _rows = null;
    nav.memory.queries[viewKey] = q;
    notifyListeners();
  }

  /// Shows the closed issues the list leaves out; or goes back to leaving them out.
  void toggleHidden() => setQuery(_q.copyWith(hideClosed: !_q.hideClosed));

  /// Opens or closes the peek panel.
  void setPeek(bool open) {
    if (peek == open) return;
    peek = open;
    notifyListeners();
  }

  /// A click moves the cursor; with Shift it also marks the range from the anchor.
  void click(String id, {required bool shift}) {
    if (shift) nav.selection.markRange(ids, id);
    nav.selection.select(id);
  }

  /// The list's keys: J/K move, X marks, ⌘A marks all, Space peeks, Enter opens, Esc clears marks or closes the peek.
  KeyEventResult onKey(LogicalKeyboardKey key, {required bool shift, required bool meta}) {
    final sel = nav.selection;
    if (key == LogicalKeyboardKey.escape && sel.marked.isNotEmpty) {
      sel.clearMarks();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && peek) {
      setPeek(false);
      return KeyEventResult.handled;
    }
    final ids = this.ids;
    if (ids.isEmpty) return KeyEventResult.ignored;
    final at = ids.indexOf(sel.current ?? '');
    if (key == LogicalKeyboardKey.keyX && at >= 0) {
      shift ? sel.markRange(ids, ids[at]) : sel.toggleMark(ids[at]);
    } else if (key == LogicalKeyboardKey.keyA && meta) {
      sel.markAll(ids);
    } else if (key == LogicalKeyboardKey.keyJ || key == LogicalKeyboardKey.arrowDown) {
      _moveCursor(ids, (at + 1).clamp(0, ids.length - 1));
    } else if (key == LogicalKeyboardKey.keyK || key == LogicalKeyboardKey.arrowUp) {
      _moveCursor(ids, (at - 1).clamp(0, ids.length - 1));
    } else if (key == LogicalKeyboardKey.space && at >= 0) {
      setPeek(!peek);
    } else if (key == LogicalKeyboardKey.enter && at >= 0) {
      nav.go(IssueTarget(ids[at]));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Puts the cursor on [ids]`[k]` and scrolls just enough to show its row.
  void _moveCursor(List<String> ids, int k) {
    final id = ids[k];
    nav.selection.select(id);
    final index = rows.indexWhere((r) => r is IssueRow && r.issue.id == id);
    if (!scroll.hasClients || index < 0) return;
    final top = index * ThemeTokens.rowHeight, view = scroll.position.viewportDimension;
    if (top < scroll.offset) {
      scroll.jumpTo(top);
    } else if (top + ThemeTokens.rowHeight > scroll.offset + view) {
      scroll.jumpTo(top + ThemeTokens.rowHeight - view);
    }
  }

  @override
  void dispose() {
    nav.memory.scrollOffsets[viewKey] = scroll.hasClients ? scroll.offset : 0;
    repository.removeListener(_workspaceChanged);
    nav.selection.removeListener(notifyListeners);
    scroll.dispose();
    super.dispose();
  }
}
