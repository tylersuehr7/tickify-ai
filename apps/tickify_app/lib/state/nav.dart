import 'package:flutter/foundation.dart';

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

/// Navigation state with history (Esc goes back).
class Nav extends ChangeNotifier {
  /// Where the main area points.
  NavTarget current = const WorkspaceTarget();
  final _history = <NavTarget>[];

  /// Whether [back] has somewhere to go.
  bool get canGoBack => _history.isNotEmpty;

  /// Opens [target], remembering where we were.
  void go(NavTarget target) {
    if (target == current) return;
    _history.add(current);
    current = target;
    notifyListeners();
  }

  /// Returns to the previous target.
  void back() {
    if (_history.isEmpty) return;
    current = _history.removeLast();
    notifyListeners();
  }
}
