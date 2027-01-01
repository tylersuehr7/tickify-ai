import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../document_editor/export.dart';
import '../issues/issue_pickers.dart';
import '../issues/issue_rules.dart';
import '../start/start_rules.dart';
import '../start/workspace_switching.dart';
import 'nav.dart';
import 'navigation_rules.dart';
import 'new_menu.dart';
import 'palette.dart';

/// What is open over the shell: one thing at a time.
sealed class ShellOverlay {
  const ShellOverlay();
}

/// The command palette or the search (⌘K, /, ⌘F).
final class PaletteOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PaletteOverlay(this.mode, {this.query = ''});

  /// Commands or search.
  final PaletteMode mode;

  /// What the input starts with ("New " from ⌘N).
  final String query;
}

/// A property picker over the page (PRD ED-1).
final class PickerOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PickerOverlay(this.spec);

  /// What it picks.
  final PickerSpec spec;
}

/// The new-issue dialog (C, PRD UX-7), in [pod] when it came from a pod's "+".
final class CreateIssueOverlay extends ShellOverlay {
  /// Creates the overlay.
  const CreateIssueOverlay({this.pod});

  /// The pod it starts in, if any.
  final String? pod;
}

/// The pod, project, document or milestone dialog, with where it starts.
final class NewThingOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewThingOverlay(this.kind, {this.pod, this.folder, this.project});

  /// What is being made.
  final NewKind kind;

  /// The pod a project starts in.
  final String? pod;

  /// The folder a document starts in: a library or a folder in one.
  final String? folder;

  /// The project a milestone belongs to.
  final String? project;
}

/// The move dialog for [issue] (PRD FI-4).
final class MoveIssueOverlay extends ShellOverlay {
  /// Creates the overlay.
  const MoveIssueOverlay(this.issue);

  /// The issue being moved.
  final String issue;
}

/// A pod's "+" menu, hanging from [anchor].
final class NewMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewMenuOverlay(this.anchor, this.pod);

  /// Where it hangs.
  final Rect anchor;

  /// The pod it is scoped to.
  final String pod;
}

/// The workspace menu, hanging from [anchor] (the sidebar's workspace name).
final class WorkspaceMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const WorkspaceMenuOverlay(this.anchor);

  /// Where it hangs.
  final Rect anchor;
}

/// The earlier versions of the note at [path].
final class HistoryOverlay extends ShellOverlay {
  /// Creates the overlay.
  const HistoryOverlay(this.path);

  /// The note.
  final String path;
}

/// What a document's version changed since the one it supersedes ([older] → [newer], F-35).
final class CompareOverlay extends ShellOverlay {
  /// Creates the overlay.
  const CompareOverlay(this.older, this.newer);

  /// The version before, and the newer one.
  final String older, newer;
}

/// A Mermaid diagram full screen.
final class MermaidDiagramOverlay extends ShellOverlay {
  /// Creates the overlay.
  const MermaidDiagramOverlay(this.code);

  /// The diagram's source.
  final String code;
}

/// The Share menu (export as PDF or HTML) for the note at [path], hanging from [anchor].
final class ShareMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const ShareMenuOverlay(this.anchor, this.path);

  /// Where it hangs.
  final Rect anchor;

  /// The note.
  final String path;
}

/// The keyboard shortcuts sheet (?).
final class ShortcutsOverlay extends ShellOverlay {
  /// Creates the overlay.
  const ShortcutsOverlay();
}

/// The make-this-folder-a-workspace dialog.
final class InitWorkspaceOverlay extends ShellOverlay {
  /// Creates the overlay.
  const InitWorkspaceOverlay();
}

/// An AI prompt to read and copy.
final class PromptOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PromptOverlay(this.title, this.text);

  /// What it is for.
  final String title;

  /// The prompt.
  final String text;
}

/// What the shell does: keeps the sidebar's keyboard highlight, opens and closes the one thing shown over the pages
/// (dialogs, menus, pickers, the palette), and routes every key (PRD UX-1, UX-9): J/K move, Enter opens, Esc goes
/// back, G then I opens the current pod's Issues, C creates, S/P/L… edit a property. The widget draws from here and
/// handles focus; nothing here touches the widget tree.
class ShellViewModel extends ChangeNotifier {
  /// Creates the model.
  ShellViewModel({required this.repository, required this.nav}) {
    repository.addListener(_pruneSelection);
    _moves = repository.moves.listen(nav.followMoves);
    nav.addListener(_followNav);
  }

  /// Does what the menu bar's File items ask (they reach the window in front): `newTab`, `closeTab`, `newWindow`.
  void onWindowCommand(String command) {
    switch (command) {
      case 'newTab' when !atStart:
        nav.newTab();
      case 'closeTab':
        atStart ? unawaited(closeWindow()) : closeTabOrWindow();
      case 'newWindow':
        newWindow();
    }
  }

  late final StreamSubscription<Map<String, String>> _moves;

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation and selection.
  final Nav nav;

  /// What is shown over the pages, if anything.
  ShellOverlay? overlay;

  /// The sidebar row the keyboard is on.
  int highlight = 0;

  /// Whether the highlight is drawn: only once J/K or the arrows have been used (a click is not keyboard navigation).
  bool keyboardHighlight = false;

  /// The main view's key handler, when one registered (a list takes J/K/Enter while it is shown).
  final mainKeys = ValueNotifier<KeyEventResult Function(LogicalKeyboardKey key)?>(null);

  Timer? _chord; // a pending "G"

  /// The sidebar's rows (folded pods show only their header).
  List<SidebarEntry> get entries {
    final ws = repository.workspace;
    return ws == null
        ? const []
        : sidebarEntries(
            ws,
            now: repository.clock.now(),
            expanded: expandedPods,
            libraryPods: nav.memory.libraryShowsPods,
            libraryProjects: nav.memory.libraryShowsProjects,
            issuesPods: nav.memory.issuesShowPods,
            issuesProjects: nav.memory.issuesShowProjects,
          );
  }

  /// Whether the sidebar is folded away (the page has the whole window).
  bool get sidebarCollapsed => nav.memory.sidebarCollapsed;

  /// Told when the sidebar is folded or brought back, to keep it as a preference.
  void Function(bool collapsed)? onSidebarCollapsed;

  /// Folds the sidebar away, or brings it back (⌘\, and the button beside the window's).
  void toggleSidebar() {
    nav.memory.sidebarCollapsed = !nav.memory.sidebarCollapsed;
    keyboardHighlight = false; // nothing to show it on, and none to start from when it is back
    onSidebarCollapsed?.call(nav.memory.sidebarCollapsed);
    notifyListeners();
  }

  /// The pods shown open in the sidebar. At first, every pod when there are a few; with more, only the one on
  /// screen (or the first). Remembered for the session.
  Set<String> get expandedPods {
    final ws = repository.workspace;
    final known = nav.memory.expandedPods;
    if (known != null || ws == null) return known ?? const {};
    final keys = (ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name))).map((t) => t.key).toList();
    return nav.memory.expandedPods = keys.length <= _openPodsAtFirst
        ? keys.toSet()
        : {_podOf(nav.current) ?? keys.first};
  }

  /// How many pods the sidebar starts with open; with more, they start folded.
  static const _openPodsAtFirst = 3;

  /// The pod whose sidebar section [at] is in, if any.
  String? _podOf(NavTarget at) => switch (sidebarSection(repository.workspace, at)) {
    PodIssuesTarget(:final pod) || PodProjectsTarget(:final pod) => pod,
    LibraryTarget(:final pod) => pod,
    _ => null,
  };

  NavTarget? _followed;

  /// Going somewhere in a folded pod opens it, so where you are always shows.
  void _followNav() {
    if (nav.current == _followed) return;
    _followed = nav.current;
    final pod = _podOf(nav.current);
    if (pod != null && !expandedPods.contains(pod)) {
      expandedPods.add(pod);
      notifyListeners();
    }
  }

  /// Opens or folds [pod]'s rows (with [open], to that state). The keyboard highlight stays on its header.
  void togglePod(String pod, {bool? open}) {
    final set = expandedPods;
    final now = open ?? !set.contains(pod);
    if (now == set.contains(pod)) return;
    now ? set.add(pod) : set.remove(pod);
    final k = entries.indexWhere((e) => e.header && e.pod == pod);
    if (k >= 0) highlight = k;
    notifyListeners();
  }

  /// The pod the highlighted row belongs to, else the first pod's.
  String? get currentPod {
    final e = entries;
    if (e.isEmpty) return null;
    return e[highlight.clamp(0, e.length - 1)].pod ?? e.where((x) => x.pod != null).firstOrNull?.pod;
  }

  /// The pod the highlighted row belongs to; null on a row that is in no pod.
  String? get _highlightRowPod {
    final e = entries;
    return e.isEmpty ? null : e[highlight.clamp(0, e.length - 1)].pod;
  }

  /// The pod of the highlighted row, while the keyboard is on the sidebar.
  String? get _highlightedPod {
    final e = entries;
    return keyboardHighlight && highlight >= 0 && highlight < e.length ? e[highlight].pod : null;
  }

  /// Whether the keyboard is on one of the tiles at the top of the sidebar.
  bool get _onTile {
    final e = entries;
    return keyboardHighlight && highlight >= 0 && highlight < e.length && e[highlight].tile;
  }

  /// Whether the Start view is shown (no workspace to navigate yet).
  bool get atStart => showsStart(repository);

  // ---------------------------------------------------------------------------------------------------------------
  // The sidebar

  /// Moves the highlight by [delta] rows, skipping headers.
  void moveHighlight(int delta) {
    final e = entries;
    if (e.isEmpty) return;
    var k = highlight;
    do {
      k = (k + delta).clamp(0, e.length - 1);
    } while (!e[k].reachable && k > 0 && k < e.length - 1);
    highlight = k;
    keyboardHighlight = true;
    notifyListeners();
  }

  /// Opens row [k] (a click or Enter; a pod's header opens or folds it); [byKeyboard] false hides the highlight.
  void openEntry(int k, {bool byKeyboard = true}) {
    final e = entries;
    if (k >= 0 && k < e.length && e[k].header && e[k].pod != null) {
      keyboardHighlight = byKeyboard;
      return togglePod(e[k].pod!);
    }
    if (k < 0 || k >= e.length || e[k].target == null) return;
    highlight = k;
    keyboardHighlight = byKeyboard;
    nav.go(e[k].target!);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Overlays

  /// Shows [o] over the pages (closing whatever was open).
  void show(ShellOverlay o) {
    overlay = o;
    notifyListeners();
  }

  /// Closes what is open.
  void close() {
    if (overlay == null) return;
    overlay = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Documents: history and sharing

  /// ⌘Z (⇧⌘Z) on the workspace's history, once the page's own undo has nothing left. A step that would delete the
  /// note open on screen (undo the creation of the document being written in) stops there, and says so: Move to trash
  /// is how it goes, and away from it ⌘Z still can.
  void _workspaceUndo({required bool redo}) {
    final ws = repository.workspace;
    final current = nav.current;
    final issue = current is IssueTarget ? ws?.issue(current.issue)?.path : null;
    final open = issue ?? documentInView;
    if (open != null && repository.stepDeletes(open, redo: redo)) {
      repository.notice.value = Notice(
        '${redo ? 'Redo' : 'Undo'} stopped: the next step would delete this ${issue != null ? 'issue' : 'document'}',
        error: true,
      );
      return;
    }
    unawaited(redo ? repository.redo() : repository.undo());
  }

  /// The note the page on screen edits as a document (a document, a project's overview, a milestone), if any.
  String? get documentInView {
    final ws = repository.workspace;
    if (ws == null) return null;
    return switch (nav.current) {
      DocTarget(:final path) => ws.notes.containsKey(path) ? path : null,
      ProjectTarget(:final project) when nav.tabOf(project) == ProjectTab.overview => ws.project(project)?.readme.path,
      MilestoneTarget(:final project, :final milestone) => ws.project(project)?.milestones[milestone]?.note.path,
      _ => null,
    };
  }

  /// Opens the earlier versions of the note at [path].
  void showHistory(String path) => show(HistoryOverlay(path));

  /// Compares the version of a document at [older] with the one at [newer].
  void compare(String older, String newer) => show(CompareOverlay(older, newer));

  /// Opens the Mermaid diagram [code] full screen.
  void showMermaidDiagram(String code) => show(MermaidDiagramOverlay(code));

  /// Opens the Share menu for the note at [path] below [anchor].
  void openShareMenu(Rect anchor, String path) => show(ShareMenuOverlay(anchor, path));

  /// Exports the note at [path] as [format] (it asks where).
  Future<void> export(String path, ExportFormat format) async {
    close();
    await exportNote(repository, path, format);
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Workspaces (the workspace menu and the palette)

  /// Opens the workspace menu below [anchor].
  void openWorkspaceMenu(Rect anchor) => show(WorkspaceMenuOverlay(anchor));

  /// The recent workspaces other than the open one, latest first.
  List<String> get otherWorkspaces => [
    for (final r in repository.recents.roots())
      if (r != repository.root) r,
  ];

  /// Opens [root] in place of the open workspace.
  Future<void> switchWorkspace(String root) async {
    close();
    _afterSwitch(await openWorkspace(repository, nav, root));
  }

  /// Asks for a folder and opens it in place of the open workspace.
  Future<void> pickAndOpenWorkspace() async {
    close();
    final dir = await pickFolder();
    if (dir != null) _afterSwitch(await openWorkspace(repository, nav, dir));
  }

  /// Asks where a new workspace goes, makes it, opens it, and asks for its first pod.
  Future<void> pickAndCreateWorkspace() async {
    close();
    final dir = await pickNewFolder();
    if (dir == null) return;
    final problem = await createWorkspace(repository, nav, dir);
    _afterSwitch(problem);
    if (problem == null) startNew(NewKind.pod);
  }

  /// Closes the open workspace: the Start view comes back, and the next launch starts there too.
  void closeWorkspace() {
    close();
    repository.close();
    nav.reset();
    _afterSwitch(null);
  }

  /// After a switch: the sidebar highlight starts over, or the reason it failed is shown.
  void _afterSwitch(String? problem) {
    if (problem != null) {
      repository.notice.value = Notice(problem, error: true);
      return;
    }
    highlight = 0;
    keyboardHighlight = false;
    notifyListeners();
  }

  /// Opens the palette in [mode] (null closes it); nothing opens without a workspace.
  void openPalette(PaletteMode? mode, {String query = ''}) {
    if (mode == null || repository.workspace == null) return close();
    show(PaletteOverlay(mode, query: query));
  }

  /// Offers to make the open folder a workspace, when it can be one.
  void offerInit() {
    if (repository.workspace?.info.canInitialize ?? false) show(const InitWorkspaceOverlay());
  }

  /// The make-it-a-workspace dialog closed; [done] means it worked, and the next step is the first pod.
  void finishInit({required bool done}) {
    close();
    if (done) startNew(NewKind.pod);
  }

  /// Opens the new-issue dialog, in [pod] when given. An issue needs no pod: without one it is the workspace's own.
  void newIssue({String? pod}) {
    if (_cannotMake(needsPod: false)) return;
    show(CreateIssueOverlay(pod: pod));
  }

  /// Opens the dialog for [kind]: the same from the menu, the palette, a page's button or a key.
  void startNew(NewKind kind, {String? pod, String? folder, String? project}) {
    if (kind == NewKind.issue) return newIssue(pod: pod);
    // A project belongs to a pod. A document does not: the workspace has a Library of its own.
    if (_cannotMake(needsPod: kind == NewKind.project || kind == NewKind.milestone)) return;
    var inProject = project;
    if (kind == NewKind.milestone) {
      inProject ??= projectInView(repository.workspace!, nav.current)?.id;
      if (inProject == null) {
        repository.notice.value = const Notice('Open a project first: milestones belong to one', error: true);
        return;
      }
    }
    show(NewThingOverlay(kind, pod: pod, folder: folder, project: inProject));
  }

  /// Opens a pod's "+" menu at [anchor].
  void openMenu(Rect anchor, String pod) => show(NewMenuOverlay(anchor, pod));

  /// A pod's Library, for a document made from its "+" menu; null leaves it to the current view.
  String? podFolder(String? pod) {
    final t = pod == null ? null : repository.workspace?.pod(pod);
    return t == null ? null : podLibrary(t);
  }

  /// Opens property [key]'s picker for [issue]; `move` opens the move dialog.
  void editProperty(String issue, String key) {
    if (key == 'move') {
      if (repository.workspace?.info.writable ?? false) show(MoveIssueOverlay(issue));
      return;
    }
    pickFor([issue], key);
  }

  /// Opens property [key]'s picker for [ids] (a multi-selection edits them as one step).
  void pickFor(List<String> ids, String key) {
    final spec = pickerFor(repository, ids, key);
    if (spec != null) show(PickerOverlay(spec));
  }

  /// Shows an AI prompt to copy.
  void showPrompt(String title, String text) => show(PromptOverlay(title, text));

  /// Copies the shown prompt (⌘↵ in its dialog) and closes it.
  void copyPrompt() {
    if (overlay case PromptOverlay(:final title, :final text)) {
      unawaited(copyText(text));
      repository.notice.value = Notice('Copied the prompt for $title. Paste it into your agent.');
      close();
    }
  }

  /// A notice that making things isn't possible right now; false when it is.
  bool _cannotMake({bool needsPod = true}) {
    final ws = repository.workspace;
    if (ws == null) return true;
    if (!ws.info.writable) {
      repository.notice.value = Notice(ws.info.notWritableReason ?? 'This folder is read-only', error: true);
      return true;
    }
    if (needsPod && ws.pods.isEmpty) {
      repository.notice.value = const Notice('Create a pod first: a project belongs to one', error: true);
      show(const NewThingOverlay(NewKind.pod));
      return true;
    }
    return false;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Keys

  /// The issue property keys act on: the issue page's, else the list's (or peek's) cursor.
  String? get targetIssue => switch (nav.current) {
    IssueTarget(:final issue) => issue,
    _ => nav.selection.current,
  };

  /// What a picker key edits: the marked issues (outside an issue page) if there are any, else [targetIssue].
  List<String> get targets {
    final ws = repository.workspace, marked = nav.selection.marked;
    if (ws != null && nav.current is! IssueTarget && marked.isNotEmpty) {
      return [
        for (final id in marked)
          if (ws.issue(id) != null) id,
      ]..sort((a, b) => ws.issue(a)!.number.compareTo(ws.issue(b)!.number));
    }
    final one = targetIssue;
    return one != null && ws?.issue(one) != null ? [one] : const [];
  }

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
      final all = k == LogicalKeyboardKey.keyI ? const AllIssuesTarget() : null;
      final allRow = all == null || _highlightRowPod != null ? -1 : entries.indexWhere((x) => x.target == all);
      if (allRow >= 0) {
        openEntry(allRow);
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

  /// Opens another window on this workspace, at the page shown (TIC-001).
  void newWindow() {
    close();
    final root = repository.root;
    unawaited(openWindow(workspace: root, at: root == null ? null : encodeTarget(nav.current)));
  }

  /// ⌘W: closes the tab shown; the window, when it is the only one.
  void closeTabOrWindow() => nav.tabs.length > 1 ? nav.closeTab(nav.activeTab) : unawaited(closeWindow());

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

  static final _sidebarKeys = {
    LogicalKeyboardKey.keyJ,
    LogicalKeyboardKey.keyK,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.enter,
  };

  static const _digits = [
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

  /// The workspace as it was at the last change: what says which ID an issue had before a move was undone.
  Workspace? _before;

  /// An issue that is gone (deleted, moved out by an external change) leaves the selection; one whose ID changed
  /// (it moved to another pod, or that move was undone) is followed, by the cursor, the marks and the pages on it.
  void _pruneSelection() {
    final ws = repository.workspace;
    if (ws == null) return;
    final before = _before;
    _before = ws;
    String? now(String id) => issueIdNow(ws, before, id);
    nav.selection.keepOnly(now);
    nav.followIssueIds((id) {
      final to = now(id);
      return to == id ? null : to;
    });
  }

  @override
  void dispose() {
    unawaited(_moves.cancel());
    repository.removeListener(_pruneSelection);
    nav.removeListener(_followNav);
    _chord?.cancel();
    mainKeys.dispose();
    super.dispose();
  }
}
