import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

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

/// The Problems view (PRD LT-1).
final class ProblemsTarget extends NavTarget {
  /// The single value.
  const ProblemsTarget();
  @override
  bool operator ==(Object other) => other is ProblemsTarget;
  @override
  int get hashCode => 1;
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

/// Where a note at [path] opens: its issue, milestone or project page, else as a doc.
NavTarget targetForPath(Workspace ws, String path) {
  switch (ws.notes[path]?.kind) {
    case NoteKind.issue:
      final i = ws.issues.values.where((i) => i.path == path).firstOrNull;
      if (i != null) return IssueTarget(i.id);
    case NoteKind.milestone:
      for (final p in ws.projects.values) {
        for (final m in p.milestones.values) {
          if (m.note.path == path) return MilestoneTarget(p.id, m.id);
        }
      }
    case NoteKind.projectReadme:
      for (final p in ws.projects.values) {
        if (p.readme.path == path) return ProjectTarget(p.id);
      }
    default:
  }
  return DocTarget(path);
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
