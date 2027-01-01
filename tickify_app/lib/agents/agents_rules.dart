/// What the Agents view shows: who is working on what right now, whose claims have gone quiet, what is waiting on
/// you, and what agents have written in their Logs lately. All of it read from the issues themselves: claims (F-18),
/// `waiting_on` and Log lines (F-24).
library;

import 'package:tickify_core/tickify_core.dart';

/// An issue an agent has claimed.
final class AgentClaim {
  /// Creates the claim row.
  const AgentClaim({
    required this.issue,
    required this.agent,
    required this.session,
    required this.since,
    required this.live,
    required this.checked,
    required this.criteria,
    this.lastLog,
  });

  /// The issue.
  final Issue issue;

  /// The agent (`claude` in `claude/orb-m1-1`).
  final String agent;

  /// The session (`orb-m1-1`), or null when the claim names none.
  final String? session;

  /// When it was claimed, or null if `claimed_at` can't be read.
  final DateTime? since;

  /// Whether the claim is still live (F-18); else it has expired and nobody has released it.
  final bool live;

  /// How many of its criteria are checked, of [criteria].
  final int checked;

  /// How many criteria it has.
  final int criteria;

  /// The latest Log line, if any.
  final LogEntry? lastLog;
}

/// An issue waiting on someone, with what was asked.
final class WaitingIssue {
  /// Creates the row.
  const WaitingIssue(this.issue, this.lastLog);

  /// The issue.
  final Issue issue;

  /// The latest Log line (usually the question), if any.
  final LogEntry? lastLog;
}

/// A Log line written by an agent.
final class AgentLogLine {
  /// Creates the row.
  const AgentLogLine(this.issue, this.entry, this.agent);

  /// The issue it is in.
  final Issue issue;

  /// The line.
  final LogEntry entry;

  /// Who wrote it: the agent's name, or `agent` when the line doesn't say which.
  final String agent;
}

/// Everything the Agents view shows, at one moment.
final class AgentsOverview {
  /// Creates the overview.
  const AgentsOverview({
    required this.working,
    required this.stalled,
    required this.waiting,
    required this.inReview,
    required this.activity,
  });

  /// Live claims, the most recent first.
  final List<AgentClaim> working;

  /// Expired claims nobody released (the agent stopped): the oldest first.
  final List<AgentClaim> stalled;

  /// Open issues waiting on a person (`waiting_on: Human`), the most recently updated first.
  final List<WaitingIssue> waiting;

  /// How many issues are In Review.
  final int inReview;

  /// Agents' Log lines from the last [activityDays] days, the newest first.
  final List<AgentLogLine> activity;

  /// Whether there is nothing to show at all.
  bool get isEmpty => working.isEmpty && stalled.isEmpty && waiting.isEmpty && activity.isEmpty;
}

/// How far back the activity feed goes.
const activityDays = 7;

/// The most activity lines shown.
const activityLimit = 60;

const _closed = {'Done', 'Canceled'};

/// `<agent>/<session>` split; a claim without a `/` is all agent.
({String agent, String? session}) splitClaim(String by) {
  final at = by.indexOf('/');
  return at < 0 ? (agent: by, session: null) : (agent: by.substring(0, at), session: by.substring(at + 1));
}

/// Every agent any pod lists (F-5 `agents`).
Set<String> knownAgents(Workspace ws) => {
  for (final t in [...ws.pods.values, ws.noPod]) ...t.agents,
};

/// Who wrote [entry], if an agent did: an author that is a listed agent, or the word `agent` (named after the
/// session's claim or another line of the session says who, else `agent`). Null for a person's line (a member, or no author: the lead).
String? agentOf(LogEntry entry, Set<String> agents, Map<String, String> sessionAgents) {
  final a = entry.author;
  if (a == null) return null;
  if (agents.contains(a)) return a;
  if (a == 'agent') return sessionAgents[entry.session] ?? 'agent';
  return null;
}

/// What the Agents view shows for [ws] at [now]. An issue with any `waiting_on` waits on a person (`Human`).
AgentsOverview agentsOverview(Workspace ws, DateTime now) {
  final agents = knownAgents(ws);
  final working = <AgentClaim>[], stalled = <AgentClaim>[], waiting = <WaitingIssue>[];
  // Session → agent, for Log lines that say only `agent`: from the claims, and from lines that name both.
  final sessionAgents = <String, String>{};
  for (final i in ws.issues.values) {
    for (final e in i.note.log) {
      if (e.session != null && agents.contains(e.author)) sessionAgents[e.session!] = e.author!;
    }
    final c = i.claim;
    if (c == null) continue;
    final (:agent, :session) = splitClaim(c.by);
    if (session != null) sessionAgents[session] = agent;
  }
  for (final i in ws.issues.values) {
    final log = i.note.log;
    final c = i.claim;
    if (c != null && !_closed.contains(i.status)) {
      final (:agent, :session) = splitClaim(c.by);
      final row = AgentClaim(
        issue: i,
        agent: agent,
        session: session,
        since: c.at,
        live: isClaimLive(ws, i, now),
        checked: i.note.criteria.where((k) => k.checked).length,
        criteria: i.note.criteria.length,
        lastLog: log.lastOrNull,
      );
      (row.live ? working : stalled).add(row);
    }
    if (i.waitingOn.isNotEmpty && !_closed.contains(i.status)) {
      waiting.add(WaitingIssue(i, log.lastOrNull));
    }
  }
  int bySince(AgentClaim a, AgentClaim b) =>
      (a.since ?? DateTime(0)).compareTo(b.since ?? DateTime(0)) * -1; // newest first; unreadable last
  working.sort((a, b) {
    final s = bySince(a, b);
    return s != 0 ? s : a.issue.id.compareTo(b.issue.id);
  });
  stalled.sort((a, b) {
    final s = -bySince(a, b);
    return s != 0 ? s : a.issue.id.compareTo(b.issue.id);
  });
  String updated(Issue i) => i.note.fields['updated']?.value?.toString() ?? '';
  waiting.sort((a, b) {
    final u = updated(b.issue).compareTo(updated(a.issue));
    return u != 0 ? u : a.issue.id.compareTo(b.issue.id);
  });

  final today = DateTime(now.year, now.month, now.day);
  final from = today.subtract(const Duration(days: activityDays - 1));
  final activity = <AgentLogLine>[];
  for (final i in ws.issues.values) {
    for (final e in i.note.log) {
      final d = DateTime.tryParse(e.date);
      if (d == null || d.isBefore(from) || d.isAfter(today)) continue;
      final who = agentOf(e, agents, sessionAgents);
      if (who != null) activity.add(AgentLogLine(i, e, who));
    }
  }
  // Newest day first; within a day, later lines in a file first, then by issue (Log dates have no time of day).
  activity.sort((a, b) {
    final d = b.entry.date.compareTo(a.entry.date);
    if (d != 0) return d;
    final i = a.issue.id.compareTo(b.issue.id);
    return i != 0 ? i : b.entry.line.compareTo(a.entry.line);
  });
  return AgentsOverview(
    working: working,
    stalled: stalled,
    waiting: waiting,
    inReview: ws.issues.values.where((i) => i.status == 'In Review').length,
    activity: activity.take(activityLimit).toList(),
  );
}

/// How long [since] was before [now], short: `just now`, `12m`, `3h 5m`, `2d 4h`.
String elapsed(DateTime since, DateTime now) {
  final d = now.difference(since);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes}m';
  if (d.inDays < 1) return d.inMinutes % 60 == 0 ? '${d.inHours}h' : '${d.inHours}h ${d.inMinutes % 60}m';
  return d.inHours % 24 == 0 ? '${d.inDays}d' : '${d.inDays}d ${d.inHours % 24}h';
}

/// The sidebar's count for Agents: claims live right now.
int liveClaimCount(Workspace ws, DateTime now) =>
    ws.issues.values.where((i) => !_closed.contains(i.status) && isClaimLive(ws, i, now)).length;
