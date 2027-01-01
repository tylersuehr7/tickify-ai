// The shell's keys: which press does what (PRD UX-9).
part of 'shell_view_model.dart';

/// Routing every key press: an overlay's few keys, the ⌘ shortcuts, then the main view, a G-chord, the issue keys
/// and the sidebar's own.
extension ShellKeys on ShellViewModel {
  /// Routes a key press. [typing] is whether a text field has focus (then only Esc is the shell's).
  KeyEventResult onKey(LogicalKeyboardKey k, {required bool meta, required bool shift, required bool typing}) {
    switch (overlay) {
      case PromptOverlay():
        if (k == LogicalKeyboardKey.escape) close();
        if (k == LogicalKeyboardKey.enter && meta) copyPrompt();
        return KeyEventResult.handled;
      case ShortcutsOverlay():
        if (k == LogicalKeyboardKey.escape || (k == LogicalKeyboardKey.slash && shift)) close();
        return KeyEventResult.handled;
      case NewMenuOverlay() || ShareMenuOverlay() || HistoryOverlay() || CompareOverlay() || MermaidDiagramOverlay():
        // The menu or dialog has the keyboard (arrows, Enter, Esc); anything else is not for the shell.
        if (k == LogicalKeyboardKey.escape) close();
        return KeyEventResult.handled;
      default:
    }
    // The Start view has its own few keys (⌘O, ⌘N, ⌘,); nothing to navigate, nothing to search yet. Windows are
    // the shell's there too: ⇧⌘N opens another, ⌘W closes this one.
    if (atStart &&
        meta &&
        overlay == null &&
        (k == LogicalKeyboardKey.keyW || (k == LogicalKeyboardKey.keyN && shift))) {
      k == LogicalKeyboardKey.keyW ? unawaited(closeWindow()) : newWindow();
      return KeyEventResult.handled;
    }
    if (atStart) {
      if (overlay is InitWorkspaceOverlay || overlay is NewThingOverlay || overlay is PickerOverlay) {
        return KeyEventResult.ignored;
      }
      return mainKeys.value?.call(k) ?? KeyEventResult.ignored;
    }
    // The shell's own ⌘ shortcuts; any other ⌘ combination goes on to the main view (⌘A marks every row).
    final handledMeta = meta && _onMetaKey(k, shift: shift, typing: typing);
    if (handledMeta) return KeyEventResult.handled;
    if (overlay is PaletteOverlay && k == LogicalKeyboardKey.escape) {
      close();
      return KeyEventResult.handled;
    }
    // Typing in a text field is the field's; Esc hands focus back to the shell (the widget does that).
    if (typing) return k == LogicalKeyboardKey.escape ? KeyEventResult.handled : KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.slash) {
      shift ? show(const ShortcutsOverlay()) : openPalette(PaletteMode.search);
      return KeyEventResult.handled;
    }
    // The main view (a list) gets first say, unless a G-chord is pending.
    final main = mainKeys.value;
    if (_chord == null && main != null && main(k) == KeyEventResult.handled) return KeyEventResult.handled;
    if (_chord != null) {
      _chord!.cancel();
      _chord = null;
      if (k == LogicalKeyboardKey.keyL) {
        openEntry(entries.indexWhere((x) => x.target == const LibraryTarget()));
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyA) {
        openEntry(entries.indexWhere((x) => x.target == const AgentsTarget()));
        return KeyEventResult.handled;
      }
      final go = switch (k) {
        LogicalKeyboardKey.keyI => PodIssuesTarget.new,
        LogicalKeyboardKey.keyP => PodProjectsTarget.new,
        // D: its documents (its Library).
        LogicalKeyboardKey.keyD => (String pod) => LibraryTarget(pod),
        _ => null,
      };
      // No pod under the highlight (a tile, or no pod at all): I goes to the workspace's Issues.
      if (k == LogicalKeyboardKey.keyI && _highlightRowPod == null) {
        openEntry(entries.indexWhere((x) => x.target == const WorkspaceIssuesTarget()));
        return KeyEventResult.handled;
      }
      if (go != null) {
        final pod = currentPod;
        if (pod != null) {
          expandedPods.add(pod); // a folded pod opens to show where it went
          openEntry(entries.indexWhere((x) => x.target == go(pod)));
        }
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.keyC && !meta && repository.workspace != null) {
      newIssue();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyE && !meta) {
      final issue = targetIssue;
      if (issue != null && repository.workspace?.issue(issue) != null) {
        if (nav.current != IssueTarget(issue)) nav.go(IssueTarget(issue));
        nav.selection.editingTitle.value = issue;
        return KeyEventResult.handled;
      }
    }
    final property = meta ? null : pickerKeys[k == LogicalKeyboardKey.keyP && shift ? 'Shift+P' : k.keyLabel];
    if (property != null && targets.isNotEmpty) {
      pickFor(targets, property);
      return KeyEventResult.handled;
    }
    // The sidebar's own keys are for a sidebar that shows.
    if (sidebarCollapsed && _sidebarKeys.contains(k)) return KeyEventResult.ignored;
    switch (k) {
      case LogicalKeyboardKey.keyJ || LogicalKeyboardKey.arrowDown:
        moveHighlight(1);
      case LogicalKeyboardKey.keyK || LogicalKeyboardKey.arrowUp:
        moveHighlight(-1);
      case LogicalKeyboardKey.enter:
        openEntry(highlight);
      // → opens the highlighted pod, ← folds it (from any of its rows).
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowLeft when _highlightedPod != null:
        togglePod(_highlightedPod!, open: k == LogicalKeyboardKey.arrowRight);
        keyboardHighlight = true;
      // Along the tiles, ← and → move as J and K do.
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowLeft when _onTile:
        moveHighlight(k == LogicalKeyboardKey.arrowRight ? 1 : -1);
      case LogicalKeyboardKey.escape:
        nav.back();
      case LogicalKeyboardKey.keyG:
        _chord = Timer(const Duration(seconds: 1), () => _chord = null);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// The ⌘ shortcuts that are the shell's; false for any other combination.
  bool _onMetaKey(LogicalKeyboardKey k, {required bool shift, required bool typing}) {
    // ⌘1…⌘8 show that tab, ⌘9 the last one (with two tabs or more).
    final digit = _digits.indexOf(k);
    if (digit >= 0) {
      if (nav.tabs.length < 2) return false;
      nav.selectTab(digit == 8 ? nav.tabs.length - 1 : digit);
      return true;
    }
    switch (k) {
      case LogicalKeyboardKey.keyN when shift:
        newWindow();
      case LogicalKeyboardKey.keyT when !shift:
        nav.newTab();
      case LogicalKeyboardKey.keyW when !shift:
        closeTabOrWindow();
      // ⇧⌘] and ⇧⌘[: the next and the previous tab.
      case LogicalKeyboardKey.braceRight:
      case LogicalKeyboardKey.bracketRight when shift:
        nav.cycleTab(1);
      case LogicalKeyboardKey.braceLeft:
      case LogicalKeyboardKey.bracketLeft when shift:
        nav.cycleTab(-1);
      case LogicalKeyboardKey.keyN:
        openPalette(PaletteMode.commands, query: 'New ');
      case LogicalKeyboardKey.comma:
        nav.go(const SettingsTarget());
      case LogicalKeyboardKey.backslash:
        toggleSidebar();
      case LogicalKeyboardKey.bracketLeft:
        nav.back();
      case LogicalKeyboardKey.bracketRight:
        nav.forward();
      case LogicalKeyboardKey.keyK:
        openPalette(overlay is PaletteOverlay ? null : PaletteMode.commands);
      case LogicalKeyboardKey.keyF:
        openPalette(PaletteMode.search);
      case LogicalKeyboardKey.keyZ when !typing:
        // A document's own undo goes first (its edits are not on the repository's history).
        if (mainKeys.value?.call(k) != KeyEventResult.handled) _workspaceUndo(redo: shift);
      case LogicalKeyboardKey.keyC when shift && !typing:
        _copyTargetId();
      default:
        return false;
    }
    return true;
  }

  Issue? get _target {
    final id = targetIssue;
    return id == null ? null : repository.workspace?.issue(id);
  }

  void _copyTargetId() {
    final i = _target;
    if (i == null) return;
    unawaited(copyText(i.id));
    repository.notice.value = Notice('Copied ${i.id}');
  }
}

/// The keys that move along the sidebar: not the shell's while the sidebar is folded away.
final _sidebarKeys = {
  LogicalKeyboardKey.keyJ,
  LogicalKeyboardKey.keyK,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.enter,
};

/// ⌘1…⌘9, in order.
const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];
