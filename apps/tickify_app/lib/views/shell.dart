import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'conflict_dialog.dart';
import 'create_dialog.dart';
import 'move_dialog.dart';
import 'palette.dart';
import 'picker.dart';
import 'pickers.dart';
import 'shell_scope.dart';
import 'sidebar.dart';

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
    setState(() => _highlight = k);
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

  /// The open property picker, if any (PRD ED-1).
  PickerSpec? _picker;

  /// Whether the create dialog is open (C, PRD UX-7).
  var _creating = false;

  /// The issue the move dialog is moving, if open (PRD FI-4).
  String? _moving;

  void _closeMove() {
    setState(() => _moving = null);
    _focus.requestFocus();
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

  void _openPalette(PaletteMode? mode) {
    setState(() => _palette = widget.controller.workspace == null ? null : mode);
    if (_palette == null) _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed;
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
      if (k == LogicalKeyboardKey.keyT) {
        final team = _currentTeam();
        if (team != null) {
          final i = _entries.indexWhere((x) => x.target == TriageTarget(team));
          _open(i);
        }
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
      final info = widget.controller.workspace!.info;
      if (!info.writable) {
        widget.controller.notice.value = Notice(info.notWritableReason ?? 'This folder is read-only', error: true);
      } else {
        setState(() => _creating = true);
      }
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
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.controller, widget.nav]),
        builder: (context, _) => Stack(
          children: [
            Positioned.fill(
              child: ShellPickers(open: _openPicker, child: _body(t)),
            ),
            if (_moving case final issue?)
              Positioned.fill(
                child: MoveDialog(controller: widget.controller, issue: issue, onClose: _closeMove),
              ),
            if (_creating)
              Positioned.fill(
                child: CreateDialog(controller: widget.controller, at: widget.nav.current, onClose: _closeCreate),
              ),
            if (_picker case final spec?)
              Positioned.fill(
                child: Picker(key: ObjectKey(spec), spec: spec, refresh: widget.controller, onClose: _closePicker),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: TickityThemeTokens.s6,
              child: NoticeToast(notice: widget.controller.notice),
            ),
            Positioned.fill(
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
                  key: ValueKey(mode),
                  mode: mode,
                  results: mode == PaletteMode.search
                      ? searchResults(widget.controller, widget.nav)
                      : paletteCommands(
                          widget.controller,
                          widget.nav,
                          openSearch: () =>
                              WidgetsBinding.instance.addPostFrameCallback((_) => _openPalette(PaletteMode.search)),
                          move: (id) => WidgetsBinding.instance.addPostFrameCallback((_) => _openPicker(id, 'move')),
                        ),
                  onClose: () => _openPalette(null),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The sidebar on the window frame, and the main view on a rounded canvas that floats beside it (Arc-style).
  Widget _body(TickityThemeTokens t) {
    const inset = TickityThemeTokens.canvasInset;
    final radius = BorderRadius.circular(TickityThemeTokens.radiusCanvas);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Sidebar(entries: _entries, current: widget.nav.current, highlight: _highlight, onOpen: _open),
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
                            if (widget.controller.workspace!.info case WorkspaceInfo(
                              writable: false,
                              :final notWritableReason,
                            ))
                              ReadOnlyBanner(reason: notWritableReason ?? 'this folder is not writable'),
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
  const ReadOnlyBanner({super.key, required this.reason});

  /// Why (from `WorkspaceInfo.notWritableReason`).
  final String reason;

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
    ProjectTarget(:final project) => project,
    MilestoneTarget(:final project, :final milestone) => '$project · $milestone',
    IssueTarget(:final issue) => issue,
    DocTarget(:final path) => path,
    ProblemsTarget() => 'Problems',
  };
  return Padding(
    padding: const EdgeInsets.all(TickityThemeTokens.s6),
    child: TText(label, kind: TextKind.title),
  );
}
