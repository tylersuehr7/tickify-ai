import 'model.dart';
import 'workspace.dart';

/// What a move to another pod changes on an issue besides its ID (F-12): what the new pod does not have is left
/// behind. [podMoveEffect] makes it; the move itself and anything that describes one before it happens use it.
final class PodMoveEffect {
  /// Creates the effect.
  const PodMoveEffect({
    required this.status,
    required this.fallsBackToTriage,
    required this.releasesClaim,
    required this.labels,
    required this.lostLabels,
    required this.clearsMilestone,
    required this.clearsParent,
  });

  /// The status it has afterwards: its own, or `Triage` when the new pod does not have that one.
  final String status;

  /// Whether [status] is `Triage` because the new pod does not have the issue's status (every pod has Triage).
  final bool fallsBackToTriage;

  /// Whether the issue is claimed and loses the claim: nobody is working on an issue that is back in Triage.
  final bool releasesClaim;

  /// The labels it keeps, in order: those the new pod has too.
  final List<String> labels;

  /// The labels it loses, in order: those the new pod does not have.
  final List<String> lostLabels;

  /// Whether it has a milestone and ends with none (no new one was given: a milestone is a project's).
  final bool clearsMilestone;

  /// Whether it has a parent epic and ends with none (no new one was given: an epic is of the issue's own project).
  final bool clearsParent;
}

/// What moving [issue] to the pod [to] (another than its own; [Workspace.noPod] for no pod) changes on it besides
/// its ID (F-12). [milestone] and [parent] are the ones the move gives it in its new project, if any.
PodMoveEffect podMoveEffect(Issue issue, Pod to, {String? milestone, String? parent}) {
  final fallsBack = !to.statuses.contains(issue.status);
  return PodMoveEffect(
    status: fallsBack ? 'Triage' : issue.status,
    fallsBackToTriage: fallsBack,
    releasesClaim: fallsBack && issue.claim != null,
    labels: [...issue.labels.where(to.labels.contains)],
    lostLabels: [...issue.labels.where((l) => !to.labels.contains(l))],
    clearsMilestone: issue.milestone != null && milestone == null,
    clearsParent: issue.parent != null && parent == null,
  );
}
