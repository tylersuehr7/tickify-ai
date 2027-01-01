import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompts.dart';
import '../common/fuzzy.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/cli_install.dart';
import '../data/platform.dart';
import '../data/search_index.dart';
import '../data/workspace_repository.dart';
import '../document_editor/export.dart';
import '../issues/issue_rules.dart';
import 'nav.dart';
import 'navigation_rules.dart';
import 'new_menu.dart';

/// A palette row: a command or a place to go.
class PaletteItem {
  /// Creates an item.
  const PaletteItem(this.group, this.title, this.run, {this.detail, this.snippet, this.id});

  /// The group (kind) it is listed under.
  final String group;

  /// What it says.
  final String title;

  /// Dim text after the title (a shortcut, a project).
  final String? detail;

  /// A search snippet, the match between `\u0001` and `\u0002`.
  final String? snippet;

  /// A stable ID for tests and keys.
  final String? id;

  /// What Enter does.
  final VoidCallback run;
}

/// Palette mode: Cmd+K commands and navigation (UX-8), or full-text search (UX-10).
enum PaletteMode {
  /// Fuzzy over commands and navigation targets.
  commands,

  /// FTS over note text, grouped by kind.
  search,
}

/// The overlay: an input over a list. Up/Down move, Enter runs, Esc or a click outside closes.
class Palette extends StatefulWidget {
  /// Creates the palette.
  const Palette({super.key, required this.mode, required this.results, required this.onClose, this.initialQuery = ''});

  /// Which palette.
  final PaletteMode mode;

  /// Text the input starts with (⌘N opens the palette on "New").
  final String initialQuery;

  /// The rows for a query, in display order (grouped rows adjacent).
  final List<PaletteItem> Function(String query) results;

  /// Closes the palette.
  final VoidCallback onClose;

  @override
  State<Palette> createState() => _PaletteState();
}

class _PaletteState extends State<Palette> {
  final _text = TextEditingController();
  final _input = FocusNode(debugLabel: 'palette');
  final _scroll = ScrollController();
  var _sel = 0;
  late List<PaletteItem> _items = widget.results(widget.initialQuery);

  static const _row = 34.0, _snippetRow = 52.0, _header = 26.0;

  @override
  void initState() {
    super.initState();
    _text.value = TextEditingValue(
      text: widget.initialQuery,
      selection: TextSelection.collapsed(offset: widget.initialQuery.length),
    );
    // Autofocus would lose to the shell, which holds focus; take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _input.requestFocus();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _query(String q) => setState(() {
    _items = widget.results(q);
    _sel = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  void _run(int k) {
    if (k < 0 || k >= _items.length) return;
    final item = _items[k];
    widget.onClose();
    item.run();
  }

  /// Top offset of each row, with group headers.
  List<(double, double)> _layout() {
    final out = <(double, double)>[];
    var y = 0.0;
    String? group;
    for (final i in _items) {
      if (i.group != group) {
        y += _header;
        group = i.group;
      }
      final h = i.snippet == null ? _row : _snippetRow;
      out.add((y, h));
      y += h;
    }
    return out;
  }

  void _move(int delta) {
    if (_items.isEmpty) return;
    setState(() => _sel = (_sel + delta).clamp(0, _items.length - 1));
    if (!_scroll.hasClients) return;
    final (top, h) = _layout()[_sel];
    final view = _scroll.position.viewportDimension, off = _scroll.offset;
    if (top - (_sel == 0 ? _header : 0) < off) {
      _scroll.jumpTo((top - _header).clamp(0, _scroll.position.maxScrollExtent));
    } else if (top + h > off + view) {
      _scroll.jumpTo(top + h - view);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey, ctrl = HardwareKeyboard.instance.isControlPressed;
    if (k == LogicalKeyboardKey.arrowDown || (ctrl && k == LogicalKeyboardKey.keyN)) {
      _move(1);
    } else if (k == LogicalKeyboardKey.arrowUp || (ctrl && k == LogicalKeyboardKey.keyP)) {
      _move(-1);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _run(_sel);
    } else if (k == LogicalKeyboardKey.escape) {
      widget.onClose();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final rows = <Widget>[];
    String? group;
    for (final (k, i) in _items.indexed) {
      if (i.group != group) {
        group = i.group;
        rows.add(
          Container(
            height: _header,
            alignment: Alignment.bottomLeft,
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s4, 0, ThemeTokens.s4, ThemeTokens.s2),
            child: TText(i.group, kind: TextKind.small),
          ),
        );
      }
      rows.add(
        _PaletteRow(item: i, selected: k == _sel, height: i.snippet == null ? _row : _snippetRow, onTap: () => _run(k)),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('palette-barrier'),
            onTap: widget.onClose,
            child: ColoredBox(color: t.bg.withValues(alpha: .5)),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.6),
          child: Focus(
            onKeyEvent: _onKey,
            child: Container(
              key: ValueKey('palette-${widget.mode.name}'),
              width: 640,
              constraints: const BoxConstraints(maxHeight: 460),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(ThemeTokens.radiusCanvas),
                boxShadow: ThemeTokens.popoverShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(ThemeTokens.s3),
                    child: TInput(
                      controller: _text,
                      focusNode: _input,
                      placeholder: widget.mode == PaletteMode.search
                          ? 'Search issues, milestones and docs'
                          : 'Type a command or go to a pod, project, milestone or issue',
                      onChanged: _query,
                    ),
                  ),
                  const TDivider(),
                  if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(ThemeTokens.s5),
                      child: TText(_text.text.trim().isEmpty ? 'Type to search' : 'No results', kind: TextKind.dim),
                    )
                  else
                    Flexible(
                      child: ListView(
                        controller: _scroll,
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
                        children: rows,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PaletteRow extends StatelessWidget {
  const _PaletteRow({required this.item, required this.selected, required this.height, required this.onTap});
  final PaletteItem item;
  final bool selected;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return GestureDetector(
      key: item.id == null ? null : ValueKey('palette-item-${item.id}'),
      onTap: onTap,
      child: Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2),
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
        decoration: BoxDecoration(
          color: selected ? t.selected : null,
          borderRadius: BorderRadius.circular(ThemeTokens.radius),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Flexible(child: TText(item.title)),
                if (item.detail != null) ...[
                  const SizedBox(width: ThemeTokens.s3),
                  Flexible(child: TText(item.detail!, kind: TextKind.small)),
                ],
              ],
            ),
            if (item.snippet != null) ...[const SizedBox(height: ThemeTokens.s1), _Snippet(item.snippet!)],
          ],
        ),
      ),
    );
  }
}

class _Snippet extends StatelessWidget {
  const _Snippet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final spans = <TextSpan>[];
    var on = false;
    for (final part in text.split(RegExp('[\u0001\u0002]'))) {
      if (part.isNotEmpty) {
        spans.add(
          TextSpan(
            text: part,
            style: on ? t.small.copyWith(color: t.text, fontWeight: FontWeight.w600) : t.small,
          ),
        );
      }
      on = !on;
    }
    return Text.rich(TextSpan(children: spans), maxLines: 1, overflow: TextOverflow.ellipsis);
  }
}

/// The Cmd+K rows (UX-8): commands on the selected issue and app commands, then pods, projects, milestones, issues and
/// docs, fuzzy-ranked against the query. An empty query lists the commands and the projects and milestones.
List<PaletteItem> Function(String) paletteCommands(
  WorkspaceRepository c,
  Nav nav, {
  required VoidCallback openSearch,
  void Function(String issue)? move,
  void Function(NewKind kind)? create,
  VoidCallback? shortcuts,
  void Function(String title, String text)? prompt,
  void Function(String root)? switchWorkspace,
  VoidCallback? openWorkspace,
  VoidCallback? createWorkspace,
  VoidCallback? closeWorkspace,
  String? document,
  void Function(String path)? showHistory,
  void Function(String path, ExportFormat format)? export,
  VoidCallback? newWindow,
  VoidCallback? toggleSidebar,
}) {
  final ws = c.workspace!;
  final selected = switch (nav.current) {
    IssueTarget(:final issue) => issue,
    _ => nav.selection.current,
  };
  final issue = selected == null ? null : ws.issue(selected);
  String abs(String rel) => p.join(c.root!, rel);
  final hasProject = projectInView(ws, nav.current) != null;
  final commands = <PaletteItem>[
    if (issue != null) ...[
      PaletteItem(
        'Commands',
        'Open ${issue.id}',
        () => nav.go(IssueTarget(issue.id)),
        detail: issue.title,
        id: 'open-issue',
      ),
      PaletteItem('Commands', 'Copy ID ${issue.id}', () => copyText(issue.id), id: 'copy-id'),
      if (prompt != null)
        PaletteItem(
          'Commands',
          'Build ${issue.id} with AI',
          () => prompt('${issue.id} ${issue.title}', issuePrompt(ws, issue, root: c.root)),
          detail: 'copy a prompt for an agent',
          id: 'ai-prompt',
        ),
      PaletteItem('Commands', 'Copy file path of ${issue.id}', () => copyText(abs(issue.path)), id: 'copy-path'),
      if (move != null)
        PaletteItem('Commands', 'Move ${issue.id} to another project or pod…', () => move(issue.id), id: 'move'),
      PaletteItem('Commands', 'Show ${issue.id} in its folder', () => showInFolder(abs(issue.path)), id: 'reveal'),
      // On its page: the optional sections it does not have yet (the page's Add section).
      if (nav.current is IssueTarget && ws.info.writable)
        for (final s in addableSections(issue))
          PaletteItem(
            'Commands',
            'Add ${s.toLowerCase()} to ${issue.id}',
            () => nav.selection.addingSection.value = (issue: issue.id, section: s),
            detail: sectionHints[s],
            id: 'add-section-$s',
          ),
    ],
    if (create != null) ...[
      PaletteItem('Create', 'New issue', () => create(NewKind.issue), detail: 'C', id: 'new-issue'),
      PaletteItem('Create', 'New project…', () => create(NewKind.project), id: 'new-project'),
      PaletteItem('Create', 'New document…', () => create(NewKind.document), id: 'new-document'),
      if (hasProject) PaletteItem('Create', 'New milestone…', () => create(NewKind.milestone), id: 'new-milestone'),
      PaletteItem('Create', 'New pod…', () => create(NewKind.pod), id: 'new-pod'),
    ],
    PaletteItem('Commands', 'Search…', openSearch, detail: '/', id: 'search'),
    if (shortcuts != null) PaletteItem('Commands', 'Keyboard shortcuts', shortcuts, detail: '?', id: 'shortcuts'),
    PaletteItem('Commands', 'Go back', nav.back, detail: 'esc', id: 'back'),
    PaletteItem('Commands', 'Go to workspace home', () => nav.go(const WorkspaceTarget()), id: 'home'),
    PaletteItem('Commands', 'Settings', () => nav.go(const SettingsTarget()), detail: '⌘,', id: 'settings'),
    PaletteItem('Commands', 'Library', () => nav.go(const LibraryTarget()), detail: 'G then L', id: 'library'),
    PaletteItem('Commands', 'Agents', () => nav.go(const AgentsTarget()), detail: 'G then A', id: 'agents'),
    PaletteItem(
      'Commands',
      'Issues',
      () => nav.go(const WorkspaceIssuesTarget()),
      detail: 'the workspace\'s',
      id: 'issues-workspace',
    ),
    PaletteItem(
      'Commands',
      'Needs attention',
      () => nav.go(const NeedsAttentionTarget()),
      detail: 'In Review',
      id: 'attention',
    ),
    if (document != null) ...[
      if (showHistory != null)
        PaletteItem('Document', 'Document history', () => showHistory(document), id: 'document-history'),
      if (export != null)
        for (final format in ExportFormat.values.reversed)
          PaletteItem(
            'Document',
            'Export as ${format.label}…',
            () => export(document, format),
            id: 'export-${format.extension}',
          ),
    ],
    PaletteItem('Window', 'Open a new tab', nav.newTab, detail: '⌘T', id: 'new-tab'),
    if (nav.tabs.length > 1)
      PaletteItem('Window', 'Close this tab', () => nav.closeTab(nav.activeTab), detail: '⌘W', id: 'close-tab'),
    if (newWindow != null) PaletteItem('Window', 'Open a new window', newWindow, detail: '⇧⌘N', id: 'new-window'),
    if (toggleSidebar != null)
      PaletteItem(
        'Window',
        nav.memory.sidebarCollapsed ? 'Show sidebar' : 'Hide sidebar',
        toggleSidebar,
        detail: '⌘\\',
        id: 'toggle-sidebar',
      ),
    PaletteItem('Commands', 'Reload workspace', c.reload, id: 'reload'),
    if (switchWorkspace != null)
      for (final r in c.recents.roots())
        if (r != c.root)
          PaletteItem(
            'Workspace',
            'Switch to ${p.basename(r)}',
            () => switchWorkspace(r),
            detail: friendlyPath(p.dirname(r)),
            id: 'switch-$r',
          ),
    if (openWorkspace != null) PaletteItem('Workspace', 'Open workspace…', openWorkspace, id: 'open-workspace'),
    if (createWorkspace != null) PaletteItem('Workspace', 'Create workspace…', createWorkspace, id: 'create-workspace'),
    if (closeWorkspace != null) PaletteItem('Workspace', 'Close workspace', closeWorkspace, id: 'close-workspace'),
    PaletteItem(
      'Commands',
      'Install Command Line Tool',
      () => c.notice.value = Notice(describeInstall(installCli(bundled: bundledCli()))),
      detail: 'tickify on the PATH',
      id: 'install-cli',
    ),
  ];
  final places = <PaletteItem>[
    for (final pod in ws.pods.values)
      PaletteItem('Pods', '${pod.name} · Issues', () => nav.go(PodIssuesTarget(pod.key)), id: 'issues-${pod.key}'),
    for (final pod in ws.pods.values) ...[
      PaletteItem(
        'Pods',
        '${pod.name} · Projects',
        () => nav.go(PodProjectsTarget(pod.key)),
        id: 'projects-${pod.key}',
      ),
      PaletteItem('Pods', '${pod.name} · Library', () => nav.go(LibraryTarget(pod.key)), id: 'library-${pod.key}'),
    ],
    for (final pr in ws.projects.values) ...[
      PaletteItem('Projects', '${pr.id} ${pr.title}', () => nav.go(ProjectTarget(pr.id)), id: 'project-${pr.id}'),
      for (final m in pr.milestones.values)
        PaletteItem(
          'Milestones',
          m.title,
          () => nav.go(MilestoneTarget(pr.id, m.id)),
          detail: '${pr.id} ${pr.title}',
          id: 'milestone-${pr.id}-${m.id}',
        ),
    ],
  ];
  final issues = [
    for (final i in ws.issues.values)
      PaletteItem('Issues', '${i.id} ${i.title}', () => nav.go(IssueTarget(i.id)), id: 'issue-${i.id}'),
  ];
  final docs = [
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.document)
        PaletteItem(
          'Docs',
          n.h1 ?? p.basenameWithoutExtension(n.path),
          () => nav.go(DocTarget(n.path)),
          detail: p.dirname(n.path),
          id: 'doc-${n.path}',
        ),
  ];
  return (query) {
    if (query.trim().isEmpty) return [...commands, ...places];
    final scored = <(int, int, PaletteItem)>[];
    for (final (k, i) in [...commands, ...places, ...issues, ...docs].indexed) {
      final s = fuzzyScore(query, i.detail == null || i.group != 'Milestones' ? i.title : '${i.title} ${i.detail}');
      if (s != null) scored.add((s, k, i));
    }
    // An exact ID ("orb-4", "ORB-004") goes first.
    final id = RegExp(r'^\s*([A-Za-z]+)-0*(\d+)\s*$').firstMatch(query);
    if (id != null) {
      final want = ws.issues.values
          .where((i) => i.podKey.toLowerCase() == id[1]!.toLowerCase() && i.number == int.parse(id[2]!))
          .firstOrNull;
      for (final (k, s) in scored.indexed) {
        if (s.$3.id == 'issue-${want?.id}') scored[k] = (1 << 20, s.$2, s.$3);
      }
    }
    scored.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    return [for (final s in scored.take(50)) s.$3];
  };
}

/// The search rows (UX-10): FTS hits grouped by kind, in this order: issues, milestones, projects, docs, other.
List<PaletteItem> Function(String) searchResults(WorkspaceRepository c, Nav nav, {int perGroup = 10}) {
  const order = [NoteKind.issue, NoteKind.milestone, NoteKind.projectReadme, NoteKind.document];
  String group(NoteKind k) => switch (k) {
    NoteKind.issue => 'Issues',
    NoteKind.milestone => 'Milestones',
    NoteKind.projectReadme => 'Projects',
    NoteKind.document => 'Docs',
    _ => 'Other',
  };
  return (query) {
    final ws = c.workspace, idx = c.search;
    if (ws == null || idx == null) return const [];
    final hits = idx.search(query).where((h) => ws.notes.containsKey(h.path)).toList();
    int rank(SearchHit h) => order.contains(h.kind) ? order.indexOf(h.kind) : order.length;
    final sorted = [for (final (k, h) in hits.indexed) (k, h)]
      ..sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2).compareTo(rank(b.$2)) : a.$1.compareTo(b.$1));
    // At most [perGroup] per kind, so every kind with a hit shows near the top.
    final seen = <NoteKind, int>{};
    sorted.retainWhere((e) => (seen[e.$2.kind] = (seen[e.$2.kind] ?? 0) + 1) <= perGroup);
    return [
      for (final (_, h) in sorted)
        PaletteItem(
          group(h.kind),
          h.kind == NoteKind.issue ? '${ws.notes[h.path]!.string('id') ?? ''} ${h.title}'.trim() : h.title,
          () => nav.go(targetForPath(ws, h.path)),
          detail: h.kind == NoteKind.issue ? null : p.dirname(h.path),
          snippet: h.snippet,
          id: 'hit-${h.path}',
        ),
    ];
  };
}
