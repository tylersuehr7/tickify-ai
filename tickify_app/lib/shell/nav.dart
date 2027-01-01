import 'package:flutter/foundation.dart';

import '../issues/issue_selection.dart';
import 'view_memory.dart';

/// Where the main area points.
sealed class NavTarget {
  const NavTarget();
}

/// The workspace overview.
final class WorkspaceTarget extends NavTarget {
  /// The single value.
  const WorkspaceTarget();
  @override
  bool operator ==(Object other) => other is WorkspaceTarget;
  @override
  int get hashCode => 0;
}

/// A pod's issues: its own and its projects', Triage included (Triage is a status, and a filter of the list).
final class PodIssuesTarget extends NavTarget {
  /// Creates the target.
  const PodIssuesTarget(this.pod);

  /// Pod key.
  final String pod;
  @override
  bool operator ==(Object other) => other is PodIssuesTarget && other.pod == pod;
  @override
  int get hashCode => Object.hash('issues', pod);
}

/// The workspace's Issues: the issues in no pod, and below them each pod's and each project's (Settings › Issues
/// says which of those it shows).
final class AllIssuesTarget extends NavTarget {
  /// The single value.
  const AllIssuesTarget();
  @override
  bool operator ==(Object other) => other is AllIssuesTarget;
  @override
  int get hashCode => 7;
}

/// A project.
final class ProjectTarget extends NavTarget {
  /// Creates the target.
  const ProjectTarget(this.project);

  /// Project ID.
  final String project;
  @override
  bool operator ==(Object other) => other is ProjectTarget && other.project == project;
  @override
  int get hashCode => project.hashCode;
}

/// A pod's projects list.
final class PodProjectsTarget extends NavTarget {
  /// Creates the target.
  const PodProjectsTarget(this.pod);

  /// Pod key.
  final String pod;
  @override
  bool operator ==(Object other) => other is PodProjectsTarget && other.pod == pod;
  @override
  int get hashCode => Object.hash('projects', pod);
}

/// The tabs of a project page.
enum ProjectTab {
  /// The project's README: the overview / requirements document, editable.
  overview('Overview'),

  /// The project's issues (list or board).
  issues('Issues'),

  /// The project's milestones: status, progress, target dates; where they are made and edited.
  milestones('Milestones'),

  /// The project's Library: its documents, in folders (`<project>/_Library`, format/v2.md F-33).
  library('Library');

  const ProjectTab(this.label);

  /// The tab's text.
  final String label;
}

/// A milestone of a project.
final class MilestoneTarget extends NavTarget {
  /// Creates the target.
  const MilestoneTarget(this.project, this.milestone);

  /// Project ID.
  final String project;

  /// `M<n>`.
  final String milestone;
  @override
  bool operator ==(Object other) =>
      other is MilestoneTarget && other.project == project && other.milestone == milestone;
  @override
  int get hashCode => Object.hash(project, milestone);
}

/// One issue.
final class IssueTarget extends NavTarget {
  /// Creates the target.
  const IssueTarget(this.issue);

  /// Issue ID.
  final String issue;
  @override
  bool operator ==(Object other) => other is IssueTarget && other.issue == issue;
  @override
  int get hashCode => issue.hashCode;
  @override
  String toString() => 'IssueTarget($issue)';
}

/// The Problems view (PRD LT-1).
final class ProblemsTarget extends NavTarget {
  /// The single value.
  const ProblemsTarget();
  @override
  bool operator ==(Object other) => other is ProblemsTarget;
  @override
  int get hashCode => 1;
}

/// Needs attention: every issue in In Review (an agent finished it and it waits on you), across the workspace.
final class NeedsAttentionTarget extends NavTarget {
  /// The single value.
  const NeedsAttentionTarget();
  @override
  bool operator ==(Object other) => other is NeedsAttentionTarget;
  @override
  int get hashCode => 3;
}

/// Agents: who is working on what right now, what waits on you, stalled claims, and agents' recent Log lines.
final class AgentsTarget extends NavTarget {
  /// The single value.
  const AgentsTarget();
  @override
  bool operator ==(Object other) => other is AgentsTarget;
  @override
  int get hashCode => 5;
}

/// A Library (format/v2.md F-33). With no [pod]: every library together, in sections (the workspace's, each pod's,
/// each project's). With [pod]: that pod's own (`Pods/<ID>/Library/`).
final class LibraryTarget extends NavTarget {
  /// The workspace's Library, or [pod]'s.
  const LibraryTarget([this.pod]);

  /// Pod key; null for the workspace's.
  final String? pod;
  @override
  bool operator ==(Object other) => other is LibraryTarget && other.pod == pod;
  @override
  int get hashCode => Object.hash('library', pod);
}

/// Settings: appearance for this computer, workflow (statuses, labels) for this workspace, and the app's version.
final class SettingsTarget extends NavTarget {
  /// The single value.
  const SettingsTarget();
  @override
  bool operator ==(Object other) => other is SettingsTarget;
  @override
  int get hashCode => 2;
}

/// A note without a page of its own (a document in a library, a README): read it, or edit it.
final class DocTarget extends NavTarget {
  /// Creates the target.
  const DocTarget(this.path);

  /// Workspace-relative path.
  final String path;
  @override
  bool operator ==(Object other) => other is DocTarget && other.path == path;
  @override
  int get hashCode => path.hashCode;
  @override
  String toString() => 'DocTarget($path)';
}

/// One tab: where it points, and where its Back and Forward go.
class _Tab {
  _Tab(this.id, this.current);
  final int id;
  NavTarget current;
  final history = <NavTarget>[];
  final forward = <NavTarget>[];
}

/// The session's UI state: the tabs (each one where the main area points when it is shown, with history: Esc goes
/// back), which issues are selected, and what each view remembers. Nothing here touches files; the workspace itself
/// is the repository's.
class Nav extends ChangeNotifier {
  /// Says that something in [memory] others show changed (the Library's toggles, which the sidebar counts by).
  void memoryChanged() => notifyListeners();

  final _open = [_Tab(0, const WorkspaceTarget())];
  var _active = 0;
  var _nextTabId = 1;

  _Tab get _tab => _open[_active];

  /// Where the main area points: the page of the tab shown.
  NavTarget get current => _tab.current;

  /// The page of each tab, in order. There is always one.
  List<NavTarget> get tabs => [for (final t in _open) t.current];

  /// Which of [tabs] is shown.
  int get activeTab => _active;

  /// What tab [k] is, whatever its place or page: it stays the same while the tab is open.
  int tabId(int k) => _open[k].id;

  /// [tabId] of the tab shown.
  int get activeTabId => _tab.id;

  /// Whether the next [go] opens a tab instead of leaving the page: set while a click that asks for one (⌘) is
  /// under way, and used up by the first place that click goes.
  bool opensInNewTab = false;

  /// Opens a tab on [target] (the page shown, when none is given). It is shown at once, beside the current tab;
  /// with [activate] false it opens behind, after the last tab, and the page stays as it is.
  void newTab({NavTarget? target, bool activate = true}) {
    final tab = _Tab(_nextTabId++, target ?? current);
    if (activate) {
      _open.insert(_active + 1, tab);
      _active++;
    } else {
      _open.add(tab);
    }
    notifyListeners();
  }

  /// Closes tab [k]. Closing the tab shown shows the one that takes its place (the one before it, at the end). The
  /// last tab does not close.
  void closeTab(int k) {
    if (_open.length < 2 || k < 0 || k >= _open.length) return;
    _open.removeAt(k);
    if (k < _active || _active >= _open.length) _active--;
    notifyListeners();
  }

  /// Shows tab [k].
  void selectTab(int k) {
    if (k < 0 || k >= _open.length || k == _active) return;
    _active = k;
    notifyListeners();
  }

  /// Shows the tab [delta] places on, going round at the ends.
  void cycleTab(int delta) => selectTab((_active + delta) % _open.length);

  /// The issue under the cursor and the ones marked for a bulk edit.
  final selection = IssueSelection();

  /// Each view's filters, scroll position and tab.
  final memory = ViewMemory();

  @override
  void dispose() {
    selection.dispose();
    super.dispose();
  }

  final _tabs = <String, ProjectTab>{};

  /// The tab a project page shows: the last one used there, Issues at first.
  ProjectTab tabOf(String project) => _tabs[project] ?? ProjectTab.issues;

  /// Switches [project]'s page to [tab].
  void setTab(String project, ProjectTab tab) {
    if (_tabs[project] == tab) return;
    _tabs[project] = tab;
    notifyListeners();
  }

  /// Opens [project] on [tab] (the Projects list opens Overview).
  void openProject(String project, {ProjectTab tab = ProjectTab.overview}) {
    _tabs[project] = tab;
    final target = ProjectTarget(project);
    if (target == current && !opensInNewTab) {
      notifyListeners();
    } else {
      go(target);
    }
  }

  /// Starts over at Home with nothing remembered: one tab, no history, no selection, no filters, scroll positions
  /// or tabs. For when another workspace opens, or this one closes.
  void reset() {
    _open
      ..clear()
      ..add(_Tab(_nextTabId++, const WorkspaceTarget()));
    _active = 0;
    opensInNewTab = false;
    _tabs.clear();
    selection.clear();
    memory.clear();
    notifyListeners();
  }

  /// Whether [back] has somewhere to go.
  bool get canGoBack => _tab.history.isNotEmpty;

  /// Points every place that shows a moved note at its new path ([moves]: old path to new): the open pages, and
  /// what back and forward go to, in every tab.
  void followMoves(Map<String, String> moves) {
    NavTarget follow(NavTarget t) => t is DocTarget && moves[t.path] != null ? DocTarget(moves[t.path]!) : t;
    var changed = false;
    for (final tab in _open) {
      final before = tab.current;
      tab.current = follow(tab.current);
      changed = changed || tab.current != before;
      for (final list in [tab.history, tab.forward]) {
        for (var k = 0; k < list.length; k++) {
          list[k] = follow(list[k]);
        }
      }
    }
    if (changed) notifyListeners();
  }

  /// Points every place that shows an issue whose ID changed (it moved to another pod, format/v2.md F-12) at the ID
  /// it has now: [now] gives it for an ID that is gone, or null.
  void followIssueIds(String? Function(String id) now) {
    final seen = <String, String?>{};
    NavTarget follow(NavTarget t) {
      if (t is! IssueTarget) return t;
      final to = seen.putIfAbsent(t.issue, () => now(t.issue));
      return to == null ? t : IssueTarget(to);
    }

    var changed = false;
    for (final tab in _open) {
      final before = tab.current;
      tab.current = follow(tab.current);
      changed = changed || tab.current != before;
      for (final list in [tab.history, tab.forward]) {
        for (var k = 0; k < list.length; k++) {
          list[k] = follow(list[k]);
        }
      }
    }
    if (changed) notifyListeners();
  }

  /// Whether [forward] has somewhere to go (after going back).
  bool get canGoForward => _tab.forward.isNotEmpty;

  /// Opens [target], remembering where we were. Going somewhere new forgets what [back] had left to go forward to.
  /// During a click that asks for a new tab ([opensInNewTab]), [target] opens in one instead, behind this page.
  void go(NavTarget target) {
    if (opensInNewTab) {
      opensInNewTab = false;
      return newTab(target: target, activate: false);
    }
    if (target == current) return;
    _tab.history.add(current);
    _tab.forward.clear();
    _tab.current = target;
    notifyListeners();
  }

  /// Returns to the previous target.
  void back() {
    final tab = _tab;
    if (tab.history.isEmpty) return;
    tab.forward.add(tab.current);
    tab.current = tab.history.removeLast();
    notifyListeners();
  }

  /// Goes to where [back] came from.
  void forward() {
    final tab = _tab;
    if (tab.forward.isEmpty) return;
    tab.history.add(tab.current);
    tab.current = tab.forward.removeLast();
    notifyListeners();
  }
}
