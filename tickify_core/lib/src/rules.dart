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

/// A human member of the pod.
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

/// Whether [blocker]'s status resolves it for its pod (F-5 `resolves_blockers`): its own pod's, wherever the issue
/// it blocks is (F-15).
bool isResolved(Workspace ws, Issue blocker) => ws.pod(blocker.podKey)!.resolvesBlockers.contains(blocker.status);

/// Whether [i] has a live claim at [now]: younger than the pod's `claim_ttl_hours` (F-18; at exactly the TTL it has
/// expired). A claim whose `claimed_at` can't be read counts as live, so nobody takes over work by accident; lint
/// reports it.
bool isClaimLive(Workspace ws, Issue i, DateTime now) {
  final c = i.claim;
  if (c == null) return false;
  if (c.at == null) return true;
  final ttl = Duration(microseconds: (ws.pod(i.podKey)!.claimTtlHours * Duration.microsecondsPerHour).round());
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

/// The first ready issue of [pod] (or of the workspace's own, which are in no project): its issues in no project
/// first (most urgent first, no priority last, then by number), then each of its projects in ID order, in that
/// project's work order ([nextIssue]). Epics are never returned. Null if nothing is ready.
Issue? nextIssueInPod(Workspace ws, Pod pod, {required DateTime now}) {
  final loose =
      ws.issues.values.where((i) => i.podKey == pod.key && i.projectId == null && i.type != IssueType.epic).toList()
        ..sort((a, b) {
          final pa = a.priority == 0 ? 5 : a.priority, pb = b.priority == 0 ? 5 : b.priority;
          return pa != pb ? pa.compareTo(pb) : a.number.compareTo(b.number);
        });
  for (final i in loose) {
    if (isReady(ws, i, now)) return i;
  }
  final projects = ws.projects.values.where((p) => p.podKey == pod.key).toList()..sort((a, b) => a.id.compareTo(b.id));
  for (final p in projects) {
    final i = nextIssue(ws, p, now: now);
    if (i != null) return i;
  }
  return null;
}

/// Whether [actor] may set [issue]'s status to [status] (PRD AG-4): the status must be one of the pod's; agents may
/// not set `agent_forbidden_statuses`; agents may set `In Review` only when every criterion is checked. The lead and
/// other humans may do both.
RuleResult checkStatusChange(Workspace ws, Issue issue, String status, Actor actor) {
  final pod = ws.pod(issue.podKey)!;
  Refused refuse(String code, String message) => Refused(Problem(code, message, path: issue.path));
  if (!pod.statuses.contains(status)) {
    return refuse(
      'rule-status-unknown',
      '"$status" is not one of ${pod.possessive} statuses: ${pod.statuses.join(', ')}',
    );
  }
  if (actor is Agent) {
    if (pod.agentForbiddenStatuses.contains(status)) {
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

/// Who Log line [e] is by, as shown (F-24): `Human` for a person (a line with no author, `Human`, or a member's name
/// from before version 2), else the agent it names (`agent`, or its name).
String logAuthor(Workspace ws, LogEntry e) {
  final a = e.author;
  if (a == null || a == waitingOnHuman) return waitingOnHuman;
  return ws.pods.values.any((p) => p.members.contains(a)) ? waitingOnHuman : a;
}

/// An issue's description (F-22): its `## Description`, or the `## Why` of a note written before version 2.
Section? descriptionSection(Note n) =>
    n.sections.where((s) => s.name == 'Description').firstOrNull ??
    n.sections.where((s) => s.name == 'Why').firstOrNull;

/// The status of [milestone] of [p] (F-27): never written, it follows from the milestone's issues, canceled ones
/// left out. `Done` when every one is Done; `In Progress` when one has been started (it is In Progress, In Review or
/// Done); `Planned` when none has, or the milestone has no issues; `Canceled` when it has issues and every one is
/// Canceled.
String milestoneStatus(Workspace ws, Project p, String milestone) {
  final issues = ws.issues.values.where((i) => i.projectId == p.id && i.milestone == milestone).toList();
  final counted = issues.where((i) => i.status != 'Canceled').toList();
  if (counted.isEmpty) return issues.isEmpty ? 'Planned' : 'Canceled';
  if (counted.every((i) => i.status == 'Done')) return 'Done';
  const started = {'In Progress', 'In Review', 'Done'};
  return counted.any((i) => started.contains(i.status)) ? 'In Progress' : 'Planned';
}

/// How far along a milestone is (UX-11): Done and In Review against the total. Statuses that resolve blockers without
/// being Done or In Review (Canceled) are left out of the total and counted in [left].
({int done, int inReview, int total, int left}) milestoneProgress(Workspace ws, Project p, String milestone) {
  final pod = ws.pod(p.podKey);
  final closed = {...?pod?.resolvesBlockers}..removeAll(const {'Done', 'In Review'});
  final issues = ws.index.workOrder(p, milestone: milestone);
  final counted = issues.where((i) => !closed.contains(i.status)).toList();
  return (
    done: counted.where((i) => i.status == 'Done').length,
    inReview: counted.where((i) => i.status == 'In Review').length,
    total: counted.length,
    left: issues.length - counted.length,
  );
}

/// Which of a pod's status lists: its issues', its projects' or its documents'.
enum StatusKind {
  /// Its issues' statuses (`statuses`).
  issue('statuses', 'issue'),

  /// Its projects' statuses (`project_statuses`).
  project('project_statuses', 'project'),

  /// Its documents' statuses (`document_statuses`, F-34).
  document('document_statuses', 'document');

  const StatusKind(this.key, this.noun);

  /// The pod README key that holds the list.
  final String key;

  /// What is in these statuses: issue, project, document.
  final String noun;
}

/// [pod]'s statuses of [kind], in workflow order.
List<String> statusesOf(Pod pod, StatusKind kind) => switch (kind) {
  StatusKind.issue => pod.statuses,
  StatusKind.project => pod.projectStatuses,
  StatusKind.document => pod.documentStatuses,
};

/// Where a new status goes in [statuses]: before the closing ones (Done, Canceled; Completed, Live), so it is part of
/// the open workflow.
int insertStatusAt(List<String> statuses) {
  final k = statuses.indexWhere((s) => const {'Done', 'Canceled', 'Completed', 'Live'}.contains(s));
  return k < 0 ? statuses.length : k;
}

/// How many of [pod]'s issues, projects or documents are in each status of [kind]. A status nothing is in is absent.
Map<String, int> statusUseCounts(Workspace ws, Pod pod, StatusKind kind) {
  final projects = ws.projects.values.where((p) => p.podKey == pod.key);
  final used = switch (kind) {
    StatusKind.issue => [for (final i in ws.issues.values.where((i) => i.podKey == pod.key)) i.status],
    StatusKind.project => [for (final p in projects) projectStatus(p)],
    StatusKind.document => [
      for (final n in podDocuments(ws, pod))
        if (documentWorkflow(ws, n) case final w?) documentStatus(w, n),
    ],
  };
  final counts = <String, int>{};
  for (final s in used) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  return counts;
}

/// How many of [pod]'s issues (or, [forProjects], projects) carry [label].
int labelUseCount(Workspace ws, Pod pod, String label, {required bool forProjects}) => forProjects
    ? ws.projects.values.where((p) => p.podKey == pod.key && p.labels.contains(label)).length
    : ws.issues.values.where((i) => i.podKey == pod.key && i.labels.contains(label)).length;

/// A pod key suggested from [name]: the initials of several words (`Payment Gateway` → `PG`), else the first three
/// letters (`Nebula` → `NEB`), made unique among [taken] with a trailing letter. Empty when [name] has too few letters.
String suggestPodKey(String name, Set<String> taken) {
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
    if (n.kind == NoteKind.template) continue;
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

/// One entry in the Library (F-33): a folder, with what is in it, or a document.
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

/// A library as a tree: the [root] folder (the workspace's `Library`, or a pod's `Pods/<ID>/Library`) with its folders
/// (empty ones included) and documents, folders first, each group in name order (case aside). Attachments are left
/// out. Empty when there is no such library yet.
LibraryEntry libraryTree(Workspace ws, {String root = libraryFolder}) {
  final prefix = '$root/';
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

  return build(root);
}

/// The Library of [pod]: `Pods/<ID>/Library` (F-33); the workspace's own (`Library`) for the workspace.
String podLibrary(Pod pod) => pod.isWorkspace ? libraryFolder : '${pod.folder}/$libraryFolder';

/// The Library of [project]: `<project folder>/Library` (F-33).
String projectLibrary(Project project) => '${project.folder}/$libraryFolder';

// ---- Reviewable documents (format/v2.md F-34) --------------------------------------------------------------------

/// The document statuses a document follows (F-34): its pod's (a pod's Library, a project's documents), or the
/// workspace's (the workspace's Library).
final class DocumentWorkflow {
  /// Creates a workflow.
  const DocumentWorkflow(this.statuses, this.finalStatuses, {this.pod});

  /// The statuses, in order; a new document starts in the first.
  final List<String> statuses;

  /// Which of [statuses] are final: the document is read-only.
  final List<String> finalStatuses;

  /// The pod whose workflow this is; null for the workspace's Library.
  final Pod? pod;

  /// Where a document starts, and what one without a `status` is in.
  String get first => statuses.firstOrNull ?? defaultDocumentStatuses.first;

  /// Whose statuses these are, for messages: `ORB's`, `the workspace's`.
  String get owner => pod?.possessive ?? "the workspace's";
}

/// The document workflow at [path] (F-34): a pod's for anything in the pod's folder, the workspace's for its
/// Library; null elsewhere.
DocumentWorkflow? documentWorkflowAt(Workspace ws, String path) {
  if (path == libraryFolder || path.startsWith('$libraryFolder/')) {
    return DocumentWorkflow(ws.info.documentStatuses, ws.info.documentFinalStatuses);
  }
  for (final t in ws.pods.values) {
    if (path.startsWith('${t.folder}/')) return podDocumentWorkflow(t);
  }
  return null;
}

/// [pod]'s document workflow: its `document_statuses` and `document_final_statuses` (F-5, F-34).
DocumentWorkflow podDocumentWorkflow(Pod pod) =>
    DocumentWorkflow(pod.documentStatuses, pod.documentFinalStatuses, pod: pod);

/// The workflow document [n] follows (F-34), or null for anything that is not a document with one.
DocumentWorkflow? documentWorkflow(Workspace ws, Note n) =>
    n.kind == NoteKind.document ? documentWorkflowAt(ws, n.path) : null;

/// Every document that has a status and versions (F-34): in a library (the workspace's or a pod's) or a project.
Iterable<Note> reviewableDocuments(Workspace ws) =>
    ws.notes.values.where((n) => n.kind == NoteKind.document && documentWorkflowAt(ws, n.path) != null);

/// The pod whose document [n] is (F-34): a document (F-32) inside a pod's folder, in its Library or a
/// project's. Null for the workspace Library's documents and for anything that is not a document.
Pod? documentPod(Workspace ws, Note n) => documentWorkflow(ws, n)?.pod;

/// [pod]'s documents: those [documentPod] gives it. The workspace itself ([Workspace.noPod]) has none: its
/// Library's documents follow the workspace's own statuses, which are not a pod's.
Iterable<Note> podDocuments(Workspace ws, Pod pod) =>
    ws.notes.values.where((n) => n.kind == NoteKind.document && n.path.startsWith('${pod.folder}/'));

/// [n]'s status (F-34): its `status`, or the [workflow]'s first when it has none.
String documentStatus(DocumentWorkflow workflow, Note n) => n.string('status') ?? workflow.first;

/// Whether the document at [path] is in one of its workflow's final statuses, and so read-only (F-34).
bool isFinalDocument(Workspace ws, String path) {
  final n = ws.notes[path];
  final w = n == null ? null : documentWorkflow(ws, n);
  return w != null && w.finalStatuses.contains(documentStatus(w, n!));
}

/// Whether [actor] may set document [n] to [status] under [workflow] (F-34): it must be one of the workflow's
/// statuses, and only a human decides anything final: an agent drafts, a person approves or rejects (or reopens).
RuleResult checkDocumentStatusChange(DocumentWorkflow workflow, Note n, String status, Actor actor) {
  Refused refuse(String code, String message) => Refused(Problem(code, message, path: n.path));
  if (!workflow.statuses.contains(status)) {
    return refuse(
      'rule-status-unknown',
      '"$status" is not one of ${workflow.owner} document statuses: ${workflow.statuses.join(', ')}',
    );
  }
  if (actor is Agent) {
    final now = documentStatus(workflow, n);
    if (workflow.finalStatuses.contains(status)) {
      return refuse('rule-forbidden-status', 'agents may not set $status: it is final, so a person decides');
    }
    if (workflow.finalStatuses.contains(now) && now != status) {
      return refuse('rule-forbidden-status', 'the document is $now, which is final: only a person reopens it');
    }
  }
  return const Allowed();
}

// ---- Document versions (format/v2.md F-35) -----------------------------------------------------------------------

final _version = RegExp(r'^(\d+)\.(\d+)$');

/// The version document [n] carries (F-35): its `version`, else `1.0`.
String documentVersion(Note n) => n.string('version') ?? '1.0';

/// The version after [version]: a minor revision (`1.3` → `1.4`) or a [major] one (`1.3` → `2.0`). Null when
/// [version] is not `<major>.<minor>`.
String? nextDocumentVersion(String version, {required bool major}) {
  final m = _version.firstMatch(version.trim());
  if (m == null) return null;
  final a = int.parse(m[1]!), b = int.parse(m[2]!);
  return major ? '${a + 1}.0' : '$a.${b + 1}';
}

/// The path of the document [n] supersedes (its `supersedes` link, resolved), or null.
String? supersededPath(Workspace ws, Note n) {
  final value = n.string('supersedes');
  if (value == null) return null;
  final target = linksIn(value).firstOrNull?.target ?? value;
  return switch (ws.resolver.resolve(target)) {
    Resolved(:final path) when path != n.path => path,
    _ => null,
  };
}

final _supersededBy = Expando<Map<String, Note>>();

/// Every superseded document's path, with the document that supersedes it (F-35). Computed once per workspace.
Map<String, Note> supersededDocuments(Workspace ws) =>
    _supersededBy[ws] ??= {for (final n in reviewableDocuments(ws)) ?supersededPath(ws, n): n};

/// Whether the document at [path] can get a new version: it is final and nothing supersedes it yet.
bool canSupersede(Workspace ws, String path) => isFinalDocument(ws, path) && !supersededDocuments(ws).containsKey(path);
