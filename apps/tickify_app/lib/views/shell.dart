import 'dart:async';

import 'package:flutter/gestures.dart' show kBackMouseButton, kForwardMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import '../state/prompts.dart';
import 'authoring_dialogs.dart';
import 'conflict_dialog.dart';
import 'create_dialog.dart';
import 'init_workspace_dialog.dart';
import 'move_dialog.dart';
import 'new_menu.dart';
import 'palette.dart';
import 'picker.dart';
import 'pickers.dart';
import 'prompt_dialog.dart';
import 'shell_scope.dart';
import 'shortcuts_dialog.dart';
import 'sidebar.dart';
import 'start_view.dart';

/// The app shell: sidebar and main area, with the keyboard map (PRD UX-1, UX-9): J/K move, Enter opens, Esc goes back,
/// G then T opens the current team's Triage.
class Shell extends StatefulWidget {
  /// Creates the shell.
  const Shell({super.key, required this.controller, required this.nav, required this.main});

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// Builds the main area for a target.
  final Widget Function(BuildContext context, NavTarget target) main;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  var _highlight = 0;

  /// Whether the sidebar's keyboard highlight is shown: only once J/K or the arrows have been used.
  var _keyboardHighlight = false;
  Timer? _chord; // pending "G" of a G-chord
  final _focus = FocusNode(debugLabel: 'shell');

  @override
  void initState() {
    super.initState();
    widget.nav.addListener(_navigated);
    widget.controller.editingTitle.addListener(_titleEditChanged);
  }

  /// The title field took focus with it when it closed: take it back.
  void _titleEditChanged() {
    if (widget.controller.editingTitle.value == null) _navigated();
  }

  @override
  void dispose() {
    widget.nav.removeListener(_navigated);
    widget.controller.editingTitle.removeListener(_titleEditChanged);
    _chord?.cancel();
    _focus.dispose();
    super.dispose();
  }

  /// A field that had focus (the Log composer, a filter) goes away with the old view: take focus back, or the
  /// next shortcut would go nowhere.
  void _navigated() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !_focus.hasFocus) _focus.requestFocus();
  });

  List<SidebarEntry> get _entries {
    final ws = widget.controller.workspace;
    return ws == null ? const [] : sidebarEntries(ws, problems: widget.controller.problems?.length);
  }

  void _move(int delta) {
    final e = _entries;
    if (e.isEmpty) return;
    var k = _highlight;
    do {
      k = (k + delta).clamp(0, e.length - 1);
    } while (e[k].target == null && k > 0 && k < e.length - 1);
    setState(() {
      _highlight = k;
      _keyboardHighlight = true;
    });
  }

  void _open(int k) {
    final e = _entries;
    if (k < 0 || k >= e.length || e[k].target == null) return;
    setState(() => _highlight = k);
    widget.nav.go(e[k].target!);
  }

  String? _currentTeam() {
    final e = _entries;
    if (e.isEmpty) return null;
    return e[_highlight.clamp(0, e.length - 1)].team ?? e.where((x) => x.team != null).firstOrNull?.team;
  }

  final _mainKeys = ValueNotifier<KeyEventResult Function(LogicalKeyboardKey key)?>(null);

  /// The open palette, if any (Cmd+K, / or Cmd+F).
  PaletteMode? _palette;

  /// What the open palette's input starts with.
  var _paletteQuery = '';

  /// The open property picker, if any (PRD ED-1).
  PickerSpec? _picker;

  /// Whether the create dialog is open (C, PRD UX-7).
  var _creating = false;

  /// The team the create dialog starts in, when it came from a team's "+".
  String? _creatingIn;

  /// The New menu, if open: where it hangs, and the team it is scoped to.
  ({Rect anchor, String? team})? _menu;

  /// The team, project or document dialog that is open, with where it starts.
  ({NewKind kind, String? team, String? folder, String? project})? _authoring;

  /// Whether the keyboard shortcuts sheet is open (?).
  var _shortcuts = false;

  /// Whether the make-it-a-workspace dialog is open.
  var _initing = false;

  /// The AI prompt being shown, if any.
  ({String title, String text, PromptKind kind})? _prompt;

  void _closePrompt() {
    setState(() => _prompt = null);
    _focus.requestFocus();
  }

  void _openInit() {
    if (widget.controller.workspace?.info.canInitialize ?? false) setState(() => _initing = true);
  }

  void _closeInit({bool done = false}) {
    setState(() => _initing = false);
    _focus.requestFocus();
    // A new workspace has no team yet: the next step is to make one.
    if (done) _startNew(NewKind.team);
  }

  /// A team's `Resources` folder, for a document made from its "+" menu; null leaves it to the current view.
  String? _teamFolder(String? team) {
    final t = team == null ? null : widget.controller.workspace?.team(team);
    return t == null ? null : '${t.folder}/Resources';
  }

  /// The issue the move dialog is moving, if open (PRD FI-4).
  String? _moving;

  void _closeMove() {
    setState(() => _moving = null);
    _focus.requestFocus();
  }

  void _openMenu(Rect anchor, String team) => setState(() => _menu = (anchor: anchor, team: team));

  void _closeMenu() {
    setState(() => _menu = null);
    _focus.requestFocus();
  }

  void _closeAuthoring() {
    setState(() => _authoring = null);
    _focus.requestFocus();
  }

  void _closeShortcuts() {
    setState(() => _shortcuts = false);
    _focus.requestFocus();
  }

  /// A notice that making things isn't possible right now; false when it is.
  bool _cannotMake({bool needsTeam = true}) {
    final ws = widget.controller.workspace;
    if (ws == null) return true;
    if (!ws.info.writable) {
      widget.controller.notice.value = Notice(ws.info.notWritableReason ?? 'This folder is read-only', error: true);
      return true;
    }
    if (needsTeam && ws.teams.isEmpty) {
      widget.controller.notice.value = const Notice(
        'Create a team first: issues and projects belong to one',
        error: true,
      );
      setState(() => _authoring = (kind: NewKind.team, team: null, folder: null, project: null));
      return true;
    }
    return false;
  }

  void _newIssue({String? team}) {
    if (_cannotMake()) return;
    setState(() {
      _menu = null;
      _creatingIn = team;
      _creating = true;
    });
  }

  /// Opens the dialog for [kind]: the same from the menu, the palette, a page's button or a key.
  void _startNew(NewKind kind, {String? team, String? folder, String? project}) {
    if (kind == NewKind.issue) return _newIssue(team: team);
    if (_cannotMake(needsTeam: kind != NewKind.team)) return;
    final ws = widget.controller.workspace!;
    var inProject = project;
    if (kind == NewKind.milestone) {
      inProject ??= projectInView(ws, widget.nav.current)?.id;
      if (inProject == null) {
        widget.controller.notice.value = const Notice('Open a project first: milestones belong to one', error: true);
        return;
      }
    }
    setState(() {
      _menu = null;
      _authoring = (kind: kind, team: team, folder: folder, project: inProject);
    });
  }

  void _closeCreate() {
    setState(() => _creating = false);
    _focus.requestFocus();
  }

  /// The issue property keys act on: the issue page's, else the list's (or peek's) selection.
  String? get _targetIssue => switch (widget.nav.current) {
    IssueTarget(:final issue) => issue,
    _ => widget.controller.selectedIssue,
  };

  /// What a picker key edits: the multi-selection (outside an issue page) if there is one, else [_targetIssue].
  List<String> get _targets {
    final c = widget.controller, ws = c.workspace;
    if (ws != null && widget.nav.current is! IssueTarget && c.selection.isNotEmpty) {
      return [
        for (final id in c.selection)
          if (ws.issue(id) != null) id,
      ]..sort((a, b) => ws.issue(a)!.number.compareTo(ws.issue(b)!.number));
    }
    final one = _targetIssue;
    return one != null && ws?.issue(one) != null ? [one] : const [];
  }

  void _openPicker(String issue, String key) {
    if (key == 'move') {
      if (widget.controller.workspace?.info.writable ?? false) setState(() => _moving = issue);
      return;
    }
    _openPickerFor([issue], key);
  }

  void _openPickerFor(List<String> ids, String key) {
    final spec = pickerFor(widget.controller, ids, key);
    if (spec != null) setState(() => _picker = spec);
  }

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  void _openPalette(PaletteMode? mode, {String query = ''}) {
    setState(() {
      _palette = widget.controller.workspace == null ? null : mode;
      _paletteQuery = query;
    });
    if (_palette == null) _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (_prompt != null) {
      if (k == LogicalKeyboardKey.escape) _closePrompt();
      if (k == LogicalKeyboardKey.enter && meta) {
        unawaited(copyText(_prompt!.text));
        widget.controller.notice.value = Notice('Copied the prompt for ${_prompt!.title}. Paste it into your agent.');
        _closePrompt();
      }
      return KeyEventResult.handled;
    }
    if (_shortcuts) {
      if (k == LogicalKeyboardKey.escape || (k == LogicalKeyboardKey.slash && shift)) _closeShortcuts();
      return KeyEventResult.handled;
    }
    if (_menu != null) {
      // The menu has the keyboard (arrows, Enter, Esc); anything else is not for the shell.
      if (k == LogicalKeyboardKey.escape) _closeMenu();
      return KeyEventResult.handled;
    }
    // The Start view has its own few keys (⌘O, ⌘N, ⌘,); nothing to navigate, nothing to search yet.
    if (showsStart(widget.controller)) {
      if (_initing || _authoring != null || _picker != null) return KeyEventResult.ignored;
      return _mainKeys.value?.call(k) ?? KeyEventResult.ignored;
    }
    if (meta && k == LogicalKeyboardKey.keyN) {
      _openPalette(PaletteMode.commands, query: 'New ');
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.comma) {
      widget.nav.go(const SettingsTarget());
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.bracketLeft) {
      widget.nav.back();
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.bracketRight) {
      widget.nav.forward();
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.keyK) {
      _openPalette(_palette == PaletteMode.commands ? null : PaletteMode.commands);
      return KeyEventResult.handled;
    }
    if (_palette != null && k == LogicalKeyboardKey.escape) {
      _openPalette(null);
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.keyF) {
      _openPalette(PaletteMode.search);
      return KeyEventResult.handled;
    }
    // Typing in a text field (the filter) is the field's: only Esc, which hands focus back to the shell.
    if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
      if (k != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
      _focus.requestFocus();
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.keyZ) {
      unawaited(HardwareKeyboard.instance.isShiftPressed ? widget.controller.redo() : widget.controller.undo());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.slash && shift) {
      setState(() => _shortcuts = true);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.slash) {
      _openPalette(PaletteMode.search);
      return KeyEventResult.handled;
    }
    // The main view (a list) gets first say, unless a G-chord is pending.
    final main = _mainKeys.value;
    if (_chord == null && main != null && main(k) == KeyEventResult.handled) return KeyEventResult.handled;
    if (_chord != null) {
      _chord!.cancel();
      _chord = null;
      final go = switch (k) {
        LogicalKeyboardKey.keyT => TriageTarget.new,
        LogicalKeyboardKey.keyI => TeamIssuesTarget.new,
        LogicalKeyboardKey.keyP => TeamProjectsTarget.new,
        LogicalKeyboardKey.keyR => TeamResourcesTarget.new,
        _ => null,
      };
      if (go != null) {
        final team = _currentTeam();
        if (team != null) _open(_entries.indexWhere((x) => x.target == go(team)));
        return KeyEventResult.handled;
      }
    }
    final label = k == LogicalKeyboardKey.keyP && HardwareKeyboard.instance.isShiftPressed ? 'Shift+P' : k.keyLabel;
    if (k == LogicalKeyboardKey.keyO && !meta ||
        (meta && HardwareKeyboard.instance.isShiftPressed && k == LogicalKeyboardKey.keyC)) {
      final id = _targetIssue, ws = widget.controller.workspace, root = widget.controller.root;
      final i = id == null ? null : ws?.issue(id);
      if (i != null && root != null) {
        if (k == LogicalKeyboardKey.keyO) {
          unawaited(openInObsidian(p.join(root, i.path)));
          widget.controller.notice.value = Notice('Opened ${i.id} in Obsidian');
        } else {
          unawaited(copyText(i.id));
          widget.controller.notice.value = Notice('Copied ${i.id}');
        }
        return KeyEventResult.handled;
      }
    }
    if (!meta && k == LogicalKeyboardKey.keyC && widget.controller.workspace != null) {
      _newIssue();
      return KeyEventResult.handled;
    }
    if (!meta && k == LogicalKeyboardKey.keyE) {
      final issue = _targetIssue;
      if (issue != null && widget.controller.workspace?.issue(issue) != null) {
        if (widget.nav.current != IssueTarget(issue)) widget.nav.go(IssueTarget(issue));
        widget.controller.editingTitle.value = issue;
        return KeyEventResult.handled;
      }
    }
    final property = meta ? null : pickerKeys[label];
    if (property != null) {
      final ids = _targets;
      if (ids.isNotEmpty) {
        _openPickerFor(ids, property);
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.keyJ || k == LogicalKeyboardKey.arrowDown) {
      _move(1);
    } else if (k == LogicalKeyboardKey.keyK || k == LogicalKeyboardKey.arrowUp) {
      _move(-1);
    } else if (k == LogicalKeyboardKey.enter) {
      _open(_highlight);
    } else if (k == LogicalKeyboardKey.escape) {
      widget.nav.back();
    } else if (k == LogicalKeyboardKey.keyG) {
      _chord = Timer(const Duration(seconds: 1), () => _chord = null);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Listener(
      // The mouse's back and forward buttons.
      onPointerDown: (e) {
        if (e.buttons & kBackMouseButton != 0) widget.nav.back();
        if (e.buttons & kForwardMouseButton != 0) widget.nav.forward();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.controller, widget.nav]),
          builder: (context, _) => Stack(
            children: [
              Positioned.fill(
                child: ShellCommands(
                  newIssue: _newIssue,
                  newProject: ({team}) => _startNew(NewKind.project, team: team),
                  newDocument: ({folder}) => _startNew(NewKind.document, folder: folder),
                  newTeam: () => _startNew(NewKind.team),
                  newMilestone: ({project}) => _startNew(NewKind.milestone, project: project),
                  pick: (spec) => setState(() => _picker = spec),
                  initWorkspace: _openInit,
                  showPrompt: (title, text, {kind = PromptKind.work}) =>
                      setState(() => _prompt = (title: title, text: text, kind: kind)),
                  child: ShellPickers(open: _openPicker, child: _body(t)),
                ),
              ),
              if (_moving case final issue?)
                Positioned.fill(
                  child: MoveDialog(controller: widget.controller, issue: issue, onClose: _closeMove),
                ),
              if (_creating)
                Positioned.fill(
                  child: CreateDialog(
                    controller: widget.controller,
                    at: widget.nav.current,
                    team: _creatingIn,
                    onClose: _closeCreate,
                  ),
                ),
              if (_authoring case final a?)
                Positioned.fill(
                  child: switch (a.kind) {
                    NewKind.team => NewTeamDialog(
                      key: const ValueKey('new-team'),
                      controller: widget.controller,
                      nav: widget.nav,
                      onClose: _closeAuthoring,
                    ),
                    NewKind.project => NewProjectDialog(
                      key: const ValueKey('new-project'),
                      controller: widget.controller,
                      nav: widget.nav,
                      team: a.team ?? _currentTeam(),
                      onClose: _closeAuthoring,
                    ),
                    NewKind.document => NewDocumentDialog(
                      key: const ValueKey('new-document'),
                      controller: widget.controller,
                      nav: widget.nav,
                      folder: a.folder,
                      onClose: _closeAuthoring,
                    ),
                    NewKind.milestone => NewMilestoneDialog(
                      key: const ValueKey('new-milestone'),
                      controller: widget.controller,
                      nav: widget.nav,
                      project: a.project!,
                      onClose: _closeAuthoring,
                    ),
                    NewKind.issue => const SizedBox.shrink(),
                  },
                ),
              if (_picker case final spec?)
                Positioned.fill(
                  child: Picker(key: ObjectKey(spec), spec: spec, refresh: widget.controller, onClose: _closePicker),
                ),
              if (_prompt case final pr?)
                Positioned.fill(
                  child: PromptDialog(
                    key: const ValueKey('prompt'),
                    controller: widget.controller,
                    title: pr.title,
                    text: pr.text,
                    kind: pr.kind,
                    onClose: _closePrompt,
                  ),
                ),
              if (_initing)
                Positioned.fill(
                  child: InitWorkspaceDialog(
                    key: const ValueKey('init-workspace'),
                    controller: widget.controller,
                    onClose: _closeInit,
                  ),
                ),
              if (_shortcuts)
                Positioned.fill(
                  child: ShortcutsDialog(key: const ValueKey('shortcuts'), onClose: _closeShortcuts),
                ),
              if (_menu case final m?)
                Positioned.fill(
                  child: NewMenu(
                    anchor: m.anchor,
                    teamName: m.team == null ? null : widget.controller.workspace?.team(m.team!)?.name,
                    onClose: _closeMenu,
                    onPick: (kind) => _startNew(kind, team: m.team, folder: _teamFolder(m.team)),
                  ),
                ),
              // Keyed: the layers above come and go (dialogs); unkeyed, the toast would be matched to another layer's
              // element when one closes in the same frame, and lose the notice it shows.
              Positioned(
                key: const ValueKey('toast-layer'),
                left: 0,
                right: 0,
                bottom: TickityThemeTokens.s6,
                child: NoticeToast(notice: widget.controller.notice),
              ),
              Positioned.fill(
                key: const ValueKey('conflict-layer'),
                child: ValueListenableBuilder(
                  valueListenable: widget.controller.conflict,
                  builder: (context, pending, _) => pending == null
                      ? const SizedBox.shrink()
                      : ConflictDialog(
                          key: ObjectKey(pending),
                          pending: pending,
                          onResolve: (mine) {
                            unawaited(widget.controller.resolveConflict(keepMine: mine));
                            _focus.requestFocus();
                          },
                        ),
                ),
              ),
              if (_palette case final mode?)
                Positioned.fill(
                  child: Palette(
                    key: ValueKey((mode, _paletteQuery)),
                    mode: mode,
                    initialQuery: _paletteQuery,
                    results: mode == PaletteMode.search
                        ? searchResults(widget.controller, widget.nav)
                        : paletteCommands(
                            widget.controller,
                            widget.nav,
                            openSearch: () =>
                                WidgetsBinding.instance.addPostFrameCallback((_) => _openPalette(PaletteMode.search)),
                            move: (id) => WidgetsBinding.instance.addPostFrameCallback((_) => _openPicker(id, 'move')),
                            create: (kind) =>
                                WidgetsBinding.instance.addPostFrameCallback((_) => _startNew(kind, folder: null)),
                            prompt: (title, text, {kind = PromptKind.work}) =>
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => setState(() => _prompt = (title: title, text: text, kind: kind)),
                                ),
                            shortcuts: () =>
                                WidgetsBinding.instance.addPostFrameCallback((_) => setState(() => _shortcuts = true)),
                          ),
                    onClose: () => _openPalette(null),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The sidebar on the window frame, and the main view on a rounded canvas that floats beside it (Arc-style); the
  /// Start view, alone, until a workspace is open.
  Widget _body(TickityThemeTokens t) {
    final start = showsStart(widget.controller);
    // Opening a workspace from the Start view: the Start view zooms past and fades, the workspace settles in.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 560),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) {
        final leavingStart = child.key == const ValueKey('start-layer');
        return FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween<double>(begin: leavingStart ? 1.06 : .97, end: 1).animate(a),
            child: child,
          ),
        );
      },
      child: start
          ? KeyedSubtree(
              key: const ValueKey('start-layer'),
              child: ShellScope(
                keys: _mainKeys,
                child: StartView(
                  controller: widget.controller,
                  nav: widget.nav,
                  onInit: _openInit,
                  onCreated: () => _startNew(NewKind.team),
                ),
              ),
            )
          : KeyedSubtree(key: const ValueKey('shell-layer'), child: _workspaceBody(t)),
    );
  }

  /// The sidebar and the canvas.
  Widget _workspaceBody(TickityThemeTokens t) {
    const inset = TickityThemeTokens.canvasInset;
    final radius = BorderRadius.circular(TickityThemeTokens.radiusCanvas);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Sidebar(
          canBack: widget.nav.canGoBack,
          canForward: widget.nav.canGoForward,
          onBack: widget.nav.back,
          onForward: widget.nav.forward,
          entries: _entries,
          current: sidebarSection(widget.controller.workspace, widget.nav.current),
          highlight: _keyboardHighlight ? _highlight : -1,
          onOpen: (k) {
            _keyboardHighlight = false; // a click is not keyboard navigation
            _open(k);
          },
          onNew: (anchor, {team}) => team == null ? null : _openMenu(anchor, team),
          onNewTeam: () => _startNew(NewKind.team),
          onShortcuts: () => setState(() => _shortcuts = true),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, inset, inset, inset),
            child: DecoratedBox(
              decoration: BoxDecoration(borderRadius: radius, boxShadow: TickityThemeTokens.canvasShadow),
              child: Container(
                key: const ValueKey('canvas'),
                clipBehavior: Clip.antiAlias,
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: t.border),
                ),
                decoration: BoxDecoration(color: t.bg, borderRadius: radius),
                child: widget.controller.workspace == null
                    ? Center(
                        child: TText(widget.controller.loading ? 'Loading…' : 'No workspace open', kind: TextKind.dim),
                      )
                    : ShellScope(
                        keys: _mainKeys,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SearchBar(onTap: () => _openPalette(PaletteMode.commands)),
                            if (widget.controller.workspace!.info case WorkspaceInfo(
                              writable: false,
                              :final notWritableReason,
                            ))
                              ReadOnlyBanner(
                                reason: notWritableReason ?? 'this folder is not writable',
                                onInit: widget.controller.workspace!.info.canInitialize ? _openInit : null,
                              ),
                            Expanded(
                              child: KeyedSubtree(
                                key: ValueKey(widget.nav.current),
                                child: widget.main(context, widget.nav.current),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The top of the canvas: one wide search field, above every page's title. It opens the command palette (⌘K):
/// search issues, projects and documents, go anywhere, make things.
class SearchBar extends StatefulWidget {
  /// Creates the bar.
  const SearchBar({super.key, required this.onTap});

  /// Opens the palette.
  final VoidCallback onTap;

  @override
  State<SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<SearchBar> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(TickityThemeTokens.s6, TickityThemeTokens.s4, TickityThemeTokens.s6, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: const ValueKey('search-bar'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: TickityThemeTokens.quick,
                height: 36,
                padding: const EdgeInsets.only(left: TickityThemeTokens.s4, right: TickityThemeTokens.s3),
                decoration: BoxDecoration(
                  color: _hover ? Color.alphaBlend(t.hover, t.raised) : t.raised,
                  border: Border.all(color: _hover ? t.accent.withValues(alpha: .45) : t.border),
                  borderRadius: BorderRadius.circular(TickityThemeTokens.radius + 2),
                ),
                child: Row(
                  children: [
                    SizedBox.square(dimension: 15, child: CustomPaint(painter: _SearchGlyph(t.textFaint))),
                    const SizedBox(width: TickityThemeTokens.s3),
                    Expanded(
                      child: Text(
                        'Search issues, projects and documents, or run a command',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(color: t.textFaint),
                      ),
                    ),
                    const TKbd('⌘K'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchGlyph extends CustomPainter {
  _SearchGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * .44, w * .44), w * .3, p);
    canvas.drawLine(Offset(w * .67, w * .67), Offset(w - 1.5, w - 1.5), p);
  }

  @override
  bool shouldRepaint(_SearchGlyph old) => old.color != color;
}

/// The last [Notice], shown for a few seconds at the bottom of the window.
class NoticeToast extends StatefulWidget {
  /// Creates the toast.
  const NoticeToast({super.key, required this.notice});

  /// The notice to show.
  final ValueNotifier<Notice?> notice;

  @override
  State<NoticeToast> createState() => _NoticeToastState();
}

class _NoticeToastState extends State<NoticeToast> {
  Notice? _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.notice.addListener(_changed);
  }

  @override
  void dispose() {
    widget.notice.removeListener(_changed);
    _hide?.cancel();
    super.dispose();
  }

  void _changed() {
    _hide?.cancel();
    setState(() => _shown = widget.notice.value);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final n = _shown;
    if (n == null) return const SizedBox.shrink();
    return Center(
      child: Container(
        key: const ValueKey('notice'),
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6 - 4, vertical: TickityThemeTokens.s3 + 1),
        decoration: BoxDecoration(
          color: t.surface,
          border: Border.all(color: n.error ? t.danger.withValues(alpha: .6) : t.border),
          borderRadius: BorderRadius.circular(99),
          boxShadow: TickityThemeTokens.popoverShadow,
        ),
        child: TText(n.text, color: n.error ? t.danger : null, maxLines: 2),
      ),
    );
  }
}

/// The read-only banner (PRD WS-6, WS-7): this folder isn't a format v1 workspace, so TickifyAI won't write to it.
class ReadOnlyBanner extends StatelessWidget {
  /// Creates the banner.
  const ReadOnlyBanner({super.key, required this.reason, this.onInit});

  /// Why (from `WorkspaceInfo.notWritableReason`).
  final String reason;

  /// Offers to make the folder a workspace, when it can be one.
  final VoidCallback? onInit;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      key: const ValueKey('read-only'),
      padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6, vertical: TickityThemeTokens.s3),
      decoration: BoxDecoration(
        color: t.warning.withValues(alpha: .14),
        border: Border(bottom: BorderSide(color: t.warning.withValues(alpha: .5))),
      ),
      child: Row(
        children: [
          TText('Read-only', color: t.warning),
          const SizedBox(width: TickityThemeTokens.s4),
          Expanded(child: TText('$reason. TickifyAI will not write to this folder.', maxLines: null)),
          if (onInit != null) ...[
            const SizedBox(width: TickityThemeTokens.s4),
            TButton(
              'Make TickifyAI workspace…',
              key: const ValueKey('banner-init'),
              kind: ButtonKind.primary,
              onPressed: onInit,
            ),
          ],
        ],
      ),
    );
  }
}

/// A placeholder main area: the target's title.
Widget placeholderMain(BuildContext context, NavTarget target) {
  final label = switch (target) {
    WorkspaceTarget() => 'Workspace',
    TriageTarget(:final team) => '$team · Triage',
    TeamIssuesTarget(:final team) => '$team · Issues',
    TeamProjectsTarget(:final team) => '$team · Projects',
    TeamResourcesTarget(:final team) => '$team · Resources',
    ProjectTarget(:final project) => project,
    MilestoneTarget(:final project, :final milestone) => '$project · $milestone',
    IssueTarget(:final issue) => issue,
    DocTarget(:final path) => path,
    ProblemsTarget() => 'Problems',
    SettingsTarget() => 'Settings',
    NeedsAttentionTarget() => 'Needs attention',
  };
  return Padding(
    padding: const EdgeInsets.all(TickityThemeTokens.s6),
    child: TText(label, kind: TextKind.title),
  );
}
