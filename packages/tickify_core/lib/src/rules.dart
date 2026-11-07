import 'model.dart';
import 'problem.dart';
import 'workspace.dart';

/// Who an edit is made as (TDP §4.2.2). Rules depend on it (PRD AG-4).
sealed class Actor {
  const Actor();
}

/// A human member of the team.
final class Human extends Actor {
  /// Creates a human actor.
  const Human(this.member);

  /// The member's name.
  final String member;
}

/// An agent with a session ID (TDP TD-15).
final class Agent extends Actor {
  /// Creates an agent actor.
  const Agent(this.name, this.session);

  /// The agent's name, e.g. `claude`.
  final String name;

  /// The session ID, e.g. `tai-m1-1`.
  final String session;

  /// `<name>/<session>`, the form of `claimed_by` (F-18).
  String get claimId => '$name/$session';
}

/// The outcome of a rule check.
sealed class RuleResult {
  const RuleResult();
}

/// The change is allowed.
final class Allowed extends RuleResult {
  /// The single allowed value.
  const Allowed();
}

/// The change is refused; [problem] says why.
final class Refused extends RuleResult {
  /// Creates a refusal.
  const Refused(this.problem);

  /// Why.
  final Problem problem;
}

/// Whether [blocker]'s status resolves it for its team (F-5 `resolves_blockers`).
bool isResolved(Workspace ws, Issue blocker) => ws.teams[blocker.teamKey]!.resolvesBlockers.contains(blocker.status);

/// Whether [i] has a live claim at [now]: younger than the team's `claim_ttl_hours` (F-18; at exactly the TTL it has
/// expired). A claim whose `claimed_at` can't be read counts as live, so nobody takes over work by accident; lint
/// reports it.
bool isClaimLive(Workspace ws, Issue i, DateTime now) {
  final c = i.claim;
  if (c == null) return false;
  if (c.at == null) return true;
  final ttl = Duration(microseconds: (ws.teams[i.teamKey]!.claimTtlHours * Duration.microsecondsPerHour).round());
  return now.difference(c.at!) < ttl;
}

/// Whether [i] is ready at [now]: `Todo`, no live claim, empty `waiting_on`, and every `blocked_by` link resolves to
/// an issue whose status resolves it. A link that doesn't resolve blocks (lint reports it).
bool isReady(Workspace ws, Issue i, DateTime now) {
  if (i.status != 'Todo' || i.waitingOn.isNotEmpty || isClaimLive(ws, i, now)) return false;
  final blockers = ws.index.blockers(i);
  return blockers.length == i.blockedBy.length && blockers.every((b) => isResolved(ws, b));
}

/// The first ready issue in [project]'s work order (PRD AG-3, TDP §5): within [milestone] if given, otherwise across
/// milestones in number order. Epics are never returned. Null if nothing is ready.
Issue? nextIssue(Workspace ws, Project project, {String? milestone, required DateTime now}) {
  for (final i in ws.index.workOrder(project, milestone: milestone)) {
    if (i.type != IssueType.epic && isReady(ws, i, now)) return i;
  }
  return null;
}

/// Whether [actor] may set [issue]'s status to [status] (PRD AG-4): the status must be one of the team's; agents may
/// not set `agent_forbidden_statuses`; agents may set `In Review` only when every criterion is checked. The lead and
/// other humans may do both.
RuleResult checkStatusChange(Workspace ws, Issue issue, String status, Actor actor) {
  final team = ws.teams[issue.teamKey]!;
  Refused refuse(String code, String message) => Refused(Problem(code, message, path: issue.path));
  if (!team.statuses.contains(status)) {
    return refuse(
      'rule-status-unknown',
      '"$status" is not one of ${team.key}\'s statuses: ${team.statuses.join(', ')}',
    );
  }
  if (actor is Agent) {
    if (team.agentForbiddenStatuses.contains(status)) {
      return refuse('rule-forbidden-status', 'agents may not set $status; set In Review and a human moves it on');
    }
    final open = issue.note.criteria.where((c) => !c.checked).length;
    if (status == 'In Review' && open > 0) {
      return refuse('rule-criteria-open', '$open criteria still open; check them (with evidence) before In Review');
    }
  }
  return const Allowed();
}
