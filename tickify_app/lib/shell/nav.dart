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

/// A team's Triage.
final class TriageTarget extends NavTarget {
  /// Creates the target.
  const TriageTarget(this.team);

  /// Team key.
  final String team;
  @override
  bool operator ==(Object other) => other is TriageTarget && other.team == team;
  @override
  int get hashCode => team.hashCode;
}

/// A team's issues: every issue of its projects and its Triage, except those still in the Triage status.
final class TeamIssuesTarget extends NavTarget {
  /// Creates the target.
  const TeamIssuesTarget(this.team);

  /// Team key.
  final String team;
  @override
  bool operator ==(Object other) => other is TeamIssuesTarget && other.team == team;
  @override
  int get hashCode => Object.hash('issues', team);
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

/// A team's projects list.
final class TeamProjectsTarget extends NavTarget {
  /// Creates the target.
  const TeamProjectsTarget(this.team);

  /// Team key.
  final String team;
  @override
  bool operator ==(Object other) => other is TeamProjectsTarget && other.team == team;
  @override
  int get hashCode => Object.hash('projects', team);
}

/// A team's documents: its `Resources/` and, grouped below, each project's.
final class TeamDocumentsTarget extends NavTarget {
  /// Creates the target.
  const TeamDocumentsTarget(this.team);

  /// Team key.
  final String team;
  @override
  bool operator ==(Object other) => other is TeamDocumentsTarget && other.team == team;
  @override
  int get hashCode => Object.hash('resources', team);
}

/// The tabs of a project page.
enum ProjectTab {
  /// The project's README: the overview / requirements document, editable.
  overview('Overview'),

  /// The project's issues (list or board).
  issues('Issues'),

  /// The project's milestones: status, progress, target dates; where they are made and edited.
  milestones('Milestones'),

  /// The project's documents.
  documents('Documents');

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

/// The Library: the workspace's own documents, in folders (`_Library/`, FORMAT.md F-37).
final class LibraryTarget extends NavTarget {
  /// The single value.
  const LibraryTarget();
  @override
  bool operator ==(Object other) => other is LibraryTarget;
  @override
  int get hashCode => 4;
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

/// A note without a page of its own (a doc under `Resources/`, a README), shown read-only.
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

/// The session's UI state: where the main area points (with history: Esc goes back), which issues are selected, and
/// what each view remembers. Nothing here touches files; the workspace itself is the repository's.
class Nav extends ChangeNotifier {
  /// Where the main area points.
  NavTarget current = const WorkspaceTarget();
  final _history = <NavTarget>[];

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
    if (target == current) {
      notifyListeners();
    } else {
      go(target);
    }
  }

  /// Starts over at Home with nothing remembered: no history, no selection, no filters, scroll positions or tabs.
  /// For when another workspace opens, or this one closes.
  void reset() {
    current = const WorkspaceTarget();
    _history.clear();
    _forward.clear();
    _tabs.clear();
    selection.clear();
    memory.clear();
    notifyListeners();
  }

  /// Whether [back] has somewhere to go.
  bool get canGoBack => _history.isNotEmpty;

  /// Points every place that shows a moved note at its new path ([moves]: old path to new): the open page, and what
  /// back and forward go to.
  void followMoves(Map<String, String> moves) {
    NavTarget follow(NavTarget t) => t is DocTarget && moves[t.path] != null ? DocTarget(moves[t.path]!) : t;
    final before = current;
    current = follow(current);
    for (final list in [_history, _forward]) {
      for (var k = 0; k < list.length; k++) {
        list[k] = follow(list[k]);
      }
    }
    if (current != before) notifyListeners();
  }

  final _forward = <NavTarget>[];

  /// Whether [forward] has somewhere to go (after going back).
  bool get canGoForward => _forward.isNotEmpty;

  /// Opens [target], remembering where we were. Going somewhere new forgets what [back] had left to go forward to.
  void go(NavTarget target) {
    if (target == current) return;
    _history.add(current);
    _forward.clear();
    current = target;
    notifyListeners();
  }

  /// Returns to the previous target.
  void back() {
    if (_history.isEmpty) return;
    _forward.add(current);
    current = _history.removeLast();
    notifyListeners();
  }

  /// Goes to where [back] came from.
  void forward() {
    if (_forward.isEmpty) return;
    _history.add(current);
    current = _forward.removeLast();
    notifyListeners();
  }
}
