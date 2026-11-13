import 'links.dart';
import 'model.dart';
import 'note.dart';
import 'parse.dart';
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

/// A project's status; a project whose README names none is in Backlog.
String projectStatus(Project p) => p.status ?? 'Backlog';

/// Whether a project is underway: In Progress (or Active, an older name).
bool isUnderway(Project p) => const {'In Progress', 'Active'}.contains(projectStatus(p));

/// Whether a project is finished: Completed, Live or Canceled.
bool isFinished(Project p) => const {'Completed', 'Live', 'Canceled'}.contains(projectStatus(p));

/// How far along a project is: issues done of those not canceled.
({int done, int total}) projectProgress(Workspace ws, Project p) {
  var done = 0, total = 0;
  for (final i in ws.issues.values) {
    if (i.projectId != p.id || i.status == 'Canceled') continue;
    total++;
    if (i.status == 'Done') done++;
  }
  return (done: done, total: total);
}

/// How far along a milestone is (UX-11): Done and In Review against the total. Statuses that resolve blockers without
/// being Done or In Review (Canceled) are left out of the total and counted in [left].
({int done, int inReview, int total, int left}) milestoneProgress(Workspace ws, Project p, String milestone) {
  final team = ws.team(p.teamKey);
  final closed = {...?team?.resolvesBlockers}..removeAll(const {'Done', 'In Review'});
  final issues = ws.index.workOrder(p, milestone: milestone);
  final counted = issues.where((i) => !closed.contains(i.status)).toList();
  return (
    done: counted.where((i) => i.status == 'Done').length,
    inReview: counted.where((i) => i.status == 'In Review').length,
    total: counted.length,
    left: issues.length - counted.length,
  );
}

/// Which of a team's three status lists: its issues', its projects' or its milestones'.
enum StatusKind {
  /// Its issues' statuses (`statuses`).
  issue('statuses', 'issue'),

  /// Its projects' statuses (`project_statuses`).
  project('project_statuses', 'project'),

  /// Its milestones' statuses (`milestone_statuses`).
  milestone('milestone_statuses', 'milestone');

  const StatusKind(this.key, this.noun);

  /// The team README key that holds the list.
  final String key;

  /// What is in these statuses: issue, project, milestone.
  final String noun;
}

/// [team]'s statuses of [kind], in workflow order.
List<String> statusesOf(Team team, StatusKind kind) => switch (kind) {
  StatusKind.issue => team.statuses,
  StatusKind.project => team.projectStatuses,
  StatusKind.milestone => team.milestoneStatuses,
};

/// Where a new status goes in [statuses]: before the closing ones (Done, Canceled; Completed, Live), so it is part of
/// the open workflow.
int insertStatusAt(List<String> statuses) {
  final k = statuses.indexWhere((s) => const {'Done', 'Canceled', 'Completed', 'Live'}.contains(s));
  return k < 0 ? statuses.length : k;
}

/// How many of [team]'s issues, projects or milestones are in each status of [kind]. A status nothing is in is absent.
Map<String, int> statusUseCounts(Workspace ws, Team team, StatusKind kind) {
  final projects = ws.projects.values.where((p) => p.teamKey == team.key);
  final used = switch (kind) {
    StatusKind.issue => [for (final i in ws.issues.values.where((i) => i.teamKey == team.key)) i.status],
    StatusKind.project => [for (final p in projects) projectStatus(p)],
    StatusKind.milestone => [
      for (final p in projects)
        for (final m in p.milestones.values) ?m.status,
    ],
  };
  final counts = <String, int>{};
  for (final s in used) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  return counts;
}

/// How many of [team]'s issues (or, [forProjects], projects) carry [label].
int labelUseCount(Workspace ws, Team team, String label, {required bool forProjects}) => forProjects
    ? ws.projects.values.where((p) => p.teamKey == team.key && p.labels.contains(label)).length
    : ws.issues.values.where((i) => i.teamKey == team.key && i.labels.contains(label)).length;

/// A team key suggested from [name]: the initials of several words (`Payment Gateway` → `PG`), else the first three
/// letters (`Nebula` → `NEB`), made unique among [taken] with a trailing letter. Empty when [name] has too few letters.
String suggestTeamKey(String name, Set<String> taken) {
  final words = name.toUpperCase().split(RegExp(r'[^A-Z]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  var key = words.length >= 2 ? words.take(4).map((w) => w[0]).join() : words.first;
  if (key.length > 3 && words.length < 2) key = key.substring(0, 3);
  if (key.length < 2) return '';
  var candidate = key;
  for (var k = 0; taken.contains(candidate) && k < 26; k++) {
    candidate = '${key.length >= 6 ? key.substring(0, 5) : key}${String.fromCharCode(65 + k)}';
  }
  return candidate;
}

/// A mention of a note in another note: the linking note's [path], the 0-based [line] the link is on, and that line's
/// [text] (trimmed), to show it in context.
final class Backlink {
  /// Creates a backlink.
  const Backlink(this.path, this.line, this.text);

  /// The linking note.
  final String path;

  /// The line the link is on (0-based).
  final int line;

  /// That line, trimmed.
  final String text;
}

final _backlinks = Expando<Map<String, List<Backlink>>>('backlinks');

/// The notes that mention [path]: their wikilinks that resolve to it (F-30, so by path, name or alias, with or without
/// a heading), once per line, in path then line order. Structure is not a mention, so frontmatter (an issue's
/// `blocked_by`, `parent`), an issue's header line (its milestone) and a milestone's `**Project:**` line are left
/// out, and templates link nothing. Worked out once per workspace snapshot.
List<Backlink> backlinksTo(Workspace ws, String path) => (_backlinks[ws] ??= _indexBacklinks(ws))[path] ?? const [];

Map<String, List<Backlink>> _indexBacklinks(Workspace ws) {
  final out = <String, List<Backlink>>{};
  final paths = ws.notes.keys.toList()..sort();
  for (final from in paths) {
    final n = ws.notes[from]!;
    if (n.kind == NoteKind.template || n.kind == NoteKind.board) continue;
    final lines = n.text.split('\n');
    final skip = <int>{?n.headerLine?.line};
    if (n.h1Line case final h?) {
      final next = lines.indexWhere((l) => l.trim().isNotEmpty, h + 1);
      if (next >= 0 && lines[next].startsWith('**Project:**')) skip.add(next);
    }
    final bodyStart = n.frontmatterEnd == null ? 0 : n.frontmatterEnd! + 1;
    final seen = <(String, int)>{};
    for (final (line, link) in linksWithLines(n.text)) {
      if (line < bodyStart || skip.contains(line)) continue;
      final r = ws.resolver.resolve(link.target);
      if (r is! Resolved || r.path == from || !seen.add((r.path, line))) continue;
      (out[r.path] ??= []).add(Backlink(from, line, lines[line].trim()));
    }
  }
  return out;
}

/// One entry in the Library (F-37): a folder, with what is in it, or a document.
final class LibraryEntry {
  /// Creates an entry.
  const LibraryEntry(this.path, this.name, {this.folder = false, this.children = const []});

  /// Workspace-relative path (a document's ends in `.md`).
  final String path;

  /// What it is called: a folder's name, a document's file name without `.md`.
  final String name;

  /// Whether it is a folder.
  final bool folder;

  /// A folder's folders (by name), then its documents (by name).
  final List<LibraryEntry> children;

  @override
  String toString() => folder ? '$name/ $children' : name;
}

/// The Library as a tree: the `_Library` folder with its folders (empty ones included) and documents, folders first,
/// each group in name order (case aside). Attachments are left out. Empty when there is no Library yet.
LibraryEntry libraryTree(Workspace ws) {
  final prefix = '$libraryFolder/';
  final folders = <String>{
    for (final f in ws.folders)
      if (f.startsWith(prefix)) f,
  };
  final documents = [
    for (final n in ws.notes.values)
      if (n.path.startsWith(prefix)) n.path,
  ];
  // Every folder a document sits in exists too.
  for (final d in documents) {
    for (var i = d.indexOf('/', prefix.length); i > 0; i = d.indexOf('/', i + 1)) {
      folders.add(d.substring(0, i));
    }
  }
  int byName(LibraryEntry a, LibraryEntry b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());
  LibraryEntry build(String path) {
    final inside = '$path/';
    bool direct(String p) => p.startsWith(inside) && !p.substring(inside.length).contains('/');
    final sub = [
      for (final f in folders)
        if (direct(f)) build(f),
    ]..sort(byName);
    final docs = [
      for (final d in documents)
        if (direct(d)) LibraryEntry(d, d.substring(inside.length, d.length - 3)),
    ]..sort(byName);
    return LibraryEntry(path, path.split('/').last, folder: true, children: [...sub, ...docs]);
  }

  return build(libraryFolder);
}
