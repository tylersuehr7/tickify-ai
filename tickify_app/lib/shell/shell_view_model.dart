import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompts.dart';
import '../common/picker.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../document_editor/export.dart';
import '../issues/issue_pickers.dart';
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

/// The new-issue dialog (C, PRD UX-7), in [team] when it came from a team's "+".
final class CreateIssueOverlay extends ShellOverlay {
  /// Creates the overlay.
  const CreateIssueOverlay({this.team});

  /// The team it starts in, if any.
  final String? team;
}

/// The team, project, document or milestone dialog, with where it starts.
final class NewThingOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewThingOverlay(this.kind, {this.team, this.folder, this.project});

  /// What is being made.
  final NewKind kind;

  /// The team a project starts in.
  final String? team;

  /// The folder a document starts in: a library, a folder in one, or a project's `Resources`.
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

/// A team's "+" menu, hanging from [anchor].
final class NewMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewMenuOverlay(this.anchor, this.team);

  /// Where it hangs.
  final Rect anchor;

  /// The team it is scoped to.
  final String team;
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

/// What a document's version changed since the one it supersedes ([older] → [newer], F-40).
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
  const PromptOverlay(this.title, this.text, this.kind);

  /// What it is for.
  final String title;

  /// The prompt.
  final String text;

  /// Work the item, or write it.
  final PromptKind kind;
}

/// What the shell does: keeps the sidebar's keyboard highlight, opens and closes the one thing shown over the pages
/// (dialogs, menus, pickers, the palette), and routes every key (PRD UX-1, UX-9): J/K move, Enter opens, Esc goes
/// back, G then T opens the current team's Triage, C creates, S/P/L… edit a property. The widget draws from here and
/// handles focus; nothing here touches the widget tree.
class ShellViewModel extends ChangeNotifier {
  /// Creates the model.
  ShellViewModel({required this.repository, required this.nav}) {
    repository.addListener(_pruneSelection);
    _moves = repository.moves.listen(nav.followMoves);
    nav.addListener(_followNav);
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

  /// The sidebar's rows (folded teams show only their header).
  List<SidebarEntry> get entries {
    final ws = repository.workspace;
    return ws == null
        ? const []
        : sidebarEntries(
            ws,
            problems: repository.problems?.length,
            now: repository.clock.now(),
            expanded: expandedTeams,
          );
  }

  /// The teams shown open in the sidebar. At first, every team when there are a few; with more, only the one on
  /// screen (or the first). Remembered for the session.
  Set<String> get expandedTeams {
    final ws = repository.workspace;
    final known = nav.memory.expandedTeams;
    if (known != null || ws == null) return known ?? const {};
    final keys = (ws.teams.values.toList()..sort((a, b) => a.name.compareTo(b.name))).map((t) => t.key).toList();
    return nav.memory.expandedTeams = keys.length <= _openTeamsAtFirst
        ? keys.toSet()
        : {_teamOf(nav.current) ?? keys.first};
  }

  /// How many teams the sidebar starts with open; with more, they start folded.
  static const _openTeamsAtFirst = 3;

  /// The team whose sidebar section [at] is in, if any.
  String? _teamOf(NavTarget at) => switch (sidebarSection(repository.workspace, at)) {
    TriageTarget(:final team) || TeamIssuesTarget(:final team) || TeamProjectsTarget(:final team) => team,
    LibraryTarget(:final team) => team,
    _ => null,
  };

  NavTarget? _followed;

  /// Going somewhere in a folded team opens it, so where you are always shows.
  void _followNav() {
    if (nav.current == _followed) return;
    _followed = nav.current;
    final team = _teamOf(nav.current);
    if (team != null && !expandedTeams.contains(team)) {
      expandedTeams.add(team);
      notifyListeners();
    }
  }

  /// Opens or folds [team]'s rows (with [open], to that state). The keyboard highlight stays on its header.
  void toggleTeam(String team, {bool? open}) {
    final set = expandedTeams;
    final now = open ?? !set.contains(team);
    if (now == set.contains(team)) return;
    now ? set.add(team) : set.remove(team);
    final k = entries.indexWhere((e) => e.header && e.team == team);
    if (k >= 0) highlight = k;
    notifyListeners();
  }

  /// The team the highlighted row belongs to, else the first team's.
  String? get currentTeam {
    final e = entries;
    if (e.isEmpty) return null;
    return e[highlight.clamp(0, e.length - 1)].team ?? e.where((x) => x.team != null).firstOrNull?.team;
  }

  /// The team of the highlighted row, while the keyboard is on the sidebar.
  String? get _highlightedTeam {
    final e = entries;
    return keyboardHighlight && highlight >= 0 && highlight < e.length ? e[highlight].team : null;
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

  /// Opens row [k] (a click or Enter; a team's header opens or folds it); [byKeyboard] false hides the highlight.
  void openEntry(int k, {bool byKeyboard = true}) {
    final e = entries;
    if (k >= 0 && k < e.length && e[k].header && e[k].team != null) {
      keyboardHighlight = byKeyboard;
      return toggleTeam(e[k].team!);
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

  /// Asks where a new workspace goes, makes it, opens it, and asks for its first team.
  Future<void> pickAndCreateWorkspace() async {
    close();
    final dir = await pickNewFolder();
    if (dir == null) return;
    final problem = await createWorkspace(repository, nav, dir);
    _afterSwitch(problem);
    if (problem == null) startNew(NewKind.team);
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

  /// The make-it-a-workspace dialog closed; [done] means it worked, and the next step is the first team.
  void finishInit({required bool done}) {
    close();
    if (done) startNew(NewKind.team);
  }

  /// Opens the new-issue dialog, in [team] when given.
  void newIssue({String? team}) {
    if (_cannotMake()) return;
    show(CreateIssueOverlay(team: team));
  }

  /// Opens the dialog for [kind]: the same from the menu, the palette, a page's button or a key.
  void startNew(NewKind kind, {String? team, String? folder, String? project}) {
    if (kind == NewKind.issue) return newIssue(team: team);
    if (_cannotMake(needsTeam: kind != NewKind.team)) return;
    var inProject = project;
    if (kind == NewKind.milestone) {
      inProject ??= projectInView(repository.workspace!, nav.current)?.id;
      if (inProject == null) {
        repository.notice.value = const Notice('Open a project first: milestones belong to one', error: true);
        return;
      }
    }
    show(NewThingOverlay(kind, team: team, folder: folder, project: inProject));
  }

  /// Opens a team's "+" menu at [anchor].
  void openMenu(Rect anchor, String team) => show(NewMenuOverlay(anchor, team));

  /// A team's Library, for a document made from its "+" menu; null leaves it to the current view.
  String? teamFolder(String? team) {
    final t = team == null ? null : repository.workspace?.team(team);
    return t == null ? null : teamLibrary(t);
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
  void showPrompt(String title, String text, {PromptKind kind = PromptKind.work}) =>
      show(PromptOverlay(title, text, kind));

  /// Copies the shown prompt (⌘↵ in its dialog) and closes it.
  void copyPrompt() {
    if (overlay case PromptOverlay(:final title, :final text)) {
      unawaited(copyText(text));
      repository.notice.value = Notice('Copied the prompt for $title. Paste it into your agent.');
      close();
    }
  }

  /// A notice that making things isn't possible right now; false when it is.
  bool _cannotMake({bool needsTeam = true}) {
    final ws = repository.workspace;
    if (ws == null) return true;
    if (!ws.info.writable) {
      repository.notice.value = Notice(ws.info.notWritableReason ?? 'This folder is read-only', error: true);
      return true;
    }
    if (needsTeam && ws.teams.isEmpty) {
      repository.notice.value = const Notice('Create a team first: issues and projects belong to one', error: true);
      show(const NewThingOverlay(NewKind.team));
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
    // The Start view has its own few keys (⌘O, ⌘N, ⌘,); nothing to navigate, nothing to search yet.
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
        LogicalKeyboardKey.keyT => TriageTarget.new,
        LogicalKeyboardKey.keyI => TeamIssuesTarget.new,
        LogicalKeyboardKey.keyP => TeamProjectsTarget.new,
        // D: its documents (its Library); R: their old name, Resources.
        LogicalKeyboardKey.keyD || LogicalKeyboardKey.keyR => (String team) => LibraryTarget(team),
        _ => null,
      };
      if (go != null) {
        final team = currentTeam;
        if (team != null) {
          expandedTeams.add(team); // a folded team opens to show where it went
          openEntry(entries.indexWhere((x) => x.target == go(team)));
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
    switch (k) {
      case LogicalKeyboardKey.keyJ || LogicalKeyboardKey.arrowDown:
        moveHighlight(1);
      case LogicalKeyboardKey.keyK || LogicalKeyboardKey.arrowUp:
        moveHighlight(-1);
      case LogicalKeyboardKey.enter:
        openEntry(highlight);
      // → opens the highlighted team, ← folds it (from any of its rows).
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowLeft when _highlightedTeam != null:
        toggleTeam(_highlightedTeam!, open: k == LogicalKeyboardKey.arrowRight);
        keyboardHighlight = true;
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
    switch (k) {
      case LogicalKeyboardKey.keyN:
        openPalette(PaletteMode.commands, query: 'New ');
      case LogicalKeyboardKey.comma:
        nav.go(const SettingsTarget());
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

  /// An issue that is gone (deleted, moved out by an external change) leaves the selection.
  void _pruneSelection() {
    final ws = repository.workspace;
    if (ws != null) nav.selection.keepOnly(ws);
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
