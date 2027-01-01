import 'package:tickify_core/tickify_core.dart';

/// How a list groups its issues.
enum GroupBy {
  /// By the pod's statuses, in workflow order.
  status,

  /// By milestone number.
  milestone,

  /// Urgent, High, Medium, Low, None.
  priority,

  /// By label (an issue appears under each of its labels).
  label,

  /// By parent epic.
  parent,

  /// By project (a pod's Triage counts as one).
  project,

  /// By pod (lists over several pods).
  pod,

  /// By where they are (the workspace's Issues): the issues in no pod, then each pod's own with each of its
  /// projects' under it, as the Library lays out its documents.
  place,

  /// One flat list.
  none,
}

/// Which issues a list shows and how (PRD UX-2, UX-4).
class IssueQuery {
  /// Creates a query.
  const IssueQuery({
    this.project,
    this.milestone,
    this.pod,
    this.podIssues = true,
    this.projectIssues = true,
    this.groupBy = GroupBy.status,
    this.text = '',
    this.triage = false,
    this.ready = false,
    this.blocked = false,
    this.claimed = false,
    this.waiting = false,
    this.board = false,
    this.hideClosed = false,
    this.statuses,
  });

  /// Show columns by status instead of a list (PRD UX-3).
  final bool board;

  /// Leave out Done and Canceled issues (lists start this way; the board always shows them).
  final bool hideClosed;

  /// Only issues in these statuses (Needs attention: In Review).
  final Set<String>? statuses;

  /// Only this project.
  final String? project;

  /// Only this milestone of [project].
  final String? milestone;

  /// Only this pod's issues: its own and its projects'.
  final String? pod;

  /// In a list over the whole workspace: whether the pods' own issues are in it, below those in no pod (Settings ›
  /// Issues).
  final bool podIssues;

  /// In a list over the whole workspace: whether the projects' issues are in it, with their pods' ([podIssues]).
  final bool projectIssues;

  /// Only issues in the Triage status: nobody has sorted them yet.
  final bool triage;

  /// Grouping.
  final GroupBy groupBy;

  /// Case-insensitive match on ID or title.
  final String text;

  /// Only ready issues.
  final bool ready;

  /// Only issues with an unresolved blocker.
  final bool blocked;

  /// Only claimed issues.
  final bool claimed;

  /// Only issues waiting on a person (`waiting_on: Human`, whoever that is).
  final bool waiting;

  /// A copy with some fields changed.
  IssueQuery copyWith({
    GroupBy? groupBy,
    String? text,
    bool? triage,
    bool? ready,
    bool? blocked,
    bool? claimed,
    bool? waiting,
    bool? board,
    bool? hideClosed,
    bool? podIssues,
    bool? projectIssues,
  }) => IssueQuery(
    project: project,
    milestone: milestone,
    pod: pod,
    podIssues: podIssues ?? this.podIssues,
    projectIssues: projectIssues ?? this.projectIssues,
    groupBy: groupBy ?? this.groupBy,
    text: text ?? this.text,
    triage: triage ?? this.triage,
    ready: ready ?? this.ready,
    blocked: blocked ?? this.blocked,
    claimed: claimed ?? this.claimed,
    waiting: waiting ?? this.waiting,
    board: board ?? this.board,
    hideClosed: hideClosed ?? this.hideClosed,
    statuses: statuses,
  );

  /// The query with every filter a person can turn on turned off and closed issues shown: everything the view is
  /// over.
  IssueQuery get unfiltered =>
      copyWith(triage: false, ready: false, blocked: false, claimed: false, waiting: false, hideClosed: false);

  /// Whether a filter chip is on.
  bool get filtered => triage || ready || blocked || claimed || waiting;
}

/// Whether the workspace's Issues lists [i] ([pods] and [projects] are Settings › Issues): one in no pod always, a
/// pod's own with [pods], a project's with both (a project's issues show under its pod's).
bool inWorkspaceIssues(Issue i, {required bool pods, required bool projects}) =>
    i.podKey == noPodKey || (pods && (i.projectId == null || projects));

/// What [GroupBy] reads as in the Group menu.
String groupLabel(GroupBy g) => switch (g) {
  GroupBy.status => 'Status',
  GroupBy.milestone => 'Milestone',
  GroupBy.priority => 'Priority',
  GroupBy.label => 'Label',
  GroupBy.parent => 'Parent epic',
  GroupBy.project => 'Project',
  GroupBy.pod => 'Pod',
  GroupBy.place => 'Pod and project',
  GroupBy.none => 'None',
};

/// A row of a list: a group header or an issue.
sealed class ListRow {
  const ListRow();
}

/// A group header with its issue count.
final class GroupRow extends ListRow {
  /// Creates a header.
  const GroupRow(this.label, this.count, {required this.key, this.status, this.pod, this.project, this.depth = 0});

  /// The group's name.
  final String label;

  /// Issues in it (a pod's count includes its projects', which are listed under it).
  final int count;

  /// Identifies the group in its list, for folding it.
  final String key;

  /// The status, when grouped by status (for the icon).
  final String? status;

  /// The pod's key, when grouped by pod (for its mark); [noPodKey] for the issues in no pod.
  final String? pod;

  /// The project's ID, for a project's group under its pod.
  final String? project;

  /// 0, or 1 for a group inside another (a project under its pod).
  final int depth;
}

/// An issue.
final class IssueRow extends ListRow {
  /// Creates an issue row.
  const IssueRow(this.issue);

  /// The issue.
  final Issue issue;
}

/// Whether [i] has a blocker that isn't resolved.
bool isBlocked(Workspace ws, Issue i) {
  final blockers = ws.index.blockers(i);
  return blockers.length < i.blockedBy.length || blockers.any((b) => !isResolved(ws, b));
}

/// The issues [q] is over before any filter: a project's (or one of its milestones') in work order; else a pod's
/// or the workspace's, in no order.
Iterable<Issue> _scope(Workspace ws, IssueQuery q) {
  final project = q.project == null ? null : ws.project(q.project!);
  if (project != null) return ws.index.workOrder(project, milestone: q.milestone);
  return ws.issues.values.where(
    (i) => q.pod == null ? inWorkspaceIssues(i, pods: q.podIssues, projects: q.projectIssues) : i.podKey == q.pod,
  );
}

/// Whether an issue passes [q]'s filters at [now].
bool Function(Issue) _filter(Workspace ws, IssueQuery q, DateTime now) {
  final text = q.text.trim().toLowerCase();
  return (i) =>
      (text.isEmpty || i.id.toLowerCase().contains(text) || i.title.toLowerCase().contains(text)) &&
      (!q.triage || i.inTriage) &&
      (!q.ready || isReady(ws, i, now)) &&
      (!q.blocked || isBlocked(ws, i)) &&
      (!q.claimed || isClaimLive(ws, i, now)) &&
      (!q.waiting || i.waitingOn.isNotEmpty) &&
      (!q.hideClosed || !i.isClosed) &&
      (q.statuses == null || q.statuses!.contains(i.status));
}

/// The rows for [q] over [ws] at [now], issues in work order within each group.
List<ListRow> listRows(Workspace ws, IssueQuery q, DateTime now) {
  final issues = _scope(ws, q).where(_filter(ws, q, now)).toList();
  // A project's are in work order already; the rest go by pod, then number.
  if (ws.project(q.project ?? '') == null) {
    issues.sort((a, b) => a.podKey == b.podKey ? a.number.compareTo(b.number) : a.podKey.compareTo(b.podKey));
  }
  if (q.groupBy == GroupBy.none) return [for (final i in issues) IssueRow(i)];
  if (q.groupBy == GroupBy.place) return _placeRows(ws, issues);
  final groups = <String, List<Issue>>{};
  final order = <String, int>{};
  final statusOf = <String, String>{};
  final podOf = <String, String>{};
  // A group is its label, except a pod's: two pods may share a name, and one may be named as the issues in no pod
  // are ("Workspace").
  void put(String label, int rank, Issue i, {String? status, String? pod}) {
    final key = pod ?? label;
    (groups[key] ??= []).add(i);
    order[key] = rank;
    if (status != null) statusOf[key] = status;
    if (pod != null) podOf[key] = pod;
  }

  for (final i in issues) {
    switch (q.groupBy) {
      case GroupBy.status:
        final statuses = ws.pod(i.podKey)?.statuses ?? const [];
        final r = statuses.indexOf(i.status);
        put(i.status, r < 0 ? 1 << 20 : r, i, status: i.status);
      case GroupBy.milestone:
        final m = i.projectId == null ? null : ws.project(i.projectId!)?.milestones[i.milestone];
        put(m?.title ?? 'No milestone', m?.number ?? 1 << 20, i);
      case GroupBy.priority:
        const names = ['None', 'Urgent', 'High', 'Medium', 'Low'];
        final p = i.priority.clamp(0, 4);
        put(names[p], p == 0 ? 5 : p, i);
      case GroupBy.label:
        if (i.labels.isEmpty) put('No label', 1 << 20, i);
        for (final l in i.labels) {
          put(l, 0, i);
        }
      case GroupBy.parent:
        final p = i.parent == null ? null : ws.index.resolveIssue(i.parent!);
        put(p == null ? 'No parent' : '${p.id} ${p.title}', p?.number ?? 1 << 20, i);
      case GroupBy.project:
        final p = i.projectId == null ? null : ws.project(i.projectId!);
        put(
          p == null ? '${ws.pod(i.podKey)?.name ?? i.podKey} · No project' : '${p.id} ${p.title}',
          p == null ? 1 << 20 : 0,
          i,
        );
      case GroupBy.pod:
        // The issues in no pod first, then the pods by name, as the sidebar and "Pod and project" list them.
        put(_podName(ws, i.podKey), i.podKey == noPodKey ? 0 : 1, i, pod: i.podKey);
      case GroupBy.place || GroupBy.none:
        break;
    }
  }
  String label(String key) => podOf.containsKey(key) ? _podName(ws, key) : key;
  final keys = groups.keys.toList()
    ..sort((a, b) => order[a] != order[b] ? order[a]!.compareTo(order[b]!) : label(a).compareTo(label(b)));
  return [
    for (final k in keys) ...[
      GroupRow(label(k), groups[k]!.length, key: '${q.groupBy.name}:$k', status: statusOf[k], pod: podOf[k]),
      for (final i in groups[k]!) IssueRow(i),
    ],
  ];
}

String _podName(Workspace ws, String pod) => ws.pod(pod)?.name ?? pod;

/// [issues] by where they are: those in no pod first ("Workspace"), then each pod by name with its own issues, and
/// under it each of its projects with theirs.
List<ListRow> _placeRows(Workspace ws, List<Issue> issues) {
  final byPod = <String, List<Issue>>{};
  for (final i in issues) {
    (byPod[i.podKey] ??= []).add(i);
  }
  String name(String pod) => _podName(ws, pod);
  final pods = byPod.keys.toList()
    ..sort((a, b) {
      if (a == noPodKey || b == noPodKey) return a == b ? 0 : (a == noPodKey ? -1 : 1);
      return name(a).compareTo(name(b));
    });
  final out = <ListRow>[];
  for (final pod in pods) {
    final all = byPod[pod]!;
    out.add(GroupRow(name(pod), all.length, key: 'place:$pod', pod: pod));
    out.addAll([
      for (final i in all)
        if (i.projectId == null) IssueRow(i),
    ]);
    final projects = {
      for (final i in all)
        if (i.projectId != null) i.projectId!,
    }.toList()..sort();
    for (final id in projects) {
      final mine = all.where((i) => i.projectId == id).toList();
      final title = ws.project(id)?.title;
      out.add(GroupRow(title == null ? id : '$id $title', mine.length, key: 'place:$pod/$id', project: id, depth: 1));
      out.addAll([for (final i in mine) IssueRow(i)]);
    }
  }
  return out;
}

/// [rows] without what is under a folded group ([collapsed] holds group keys): a folded pod hides its projects too.
List<ListRow> visibleRows(List<ListRow> rows, Set<String> collapsed) {
  if (collapsed.isEmpty) return rows;
  var hidden = false, hiddenInside = false;
  final out = <ListRow>[];
  for (final r in rows) {
    if (r is GroupRow) {
      if (r.depth == 0) {
        hidden = collapsed.contains(r.key);
        hiddenInside = false;
        out.add(r);
      } else {
        hiddenInside = collapsed.contains(r.key);
        if (!hidden) out.add(r);
      }
    } else if (!hidden && !hiddenInside) {
      out.add(r);
    }
  }
  return out;
}

/// How many issues the view of [q] has in Triage, whatever else is filtered: what its Triage chip counts.
int triageCount(Workspace ws, IssueQuery q, DateTime now) =>
    _scope(ws, q).where(_filter(ws, q.unfiltered.copyWith(triage: true), now)).length;

/// Whether the view of [q] has any issue at all, with every filter off and closed ones shown.
bool hasIssues(Workspace ws, IssueQuery q, DateTime now) => _scope(ws, q).any(_filter(ws, q.unfiltered, now));

/// The closed issues of the list of [q], counted by status (`{'Done': 3, 'Canceled': 1}`): what it leaves out
/// while it hides closed issues, and what it shows more of when it does not. The filters that are on still apply.
Map<String, int> closedCounts(Workspace ws, IssueQuery q, DateTime now) {
  final counts = <String, int>{};
  for (final i in _scope(ws, q).where(_filter(ws, q.copyWith(hideClosed: false), now))) {
    if (i.isClosed) counts[i.status] = (counts[i.status] ?? 0) + 1;
  }
  return counts;
}

/// A board column: a status and its issues in work order. [known] is false for a status outside the pod's list.
class BoardColumn {
  /// Creates a column.
  const BoardColumn(this.status, this.issues, {this.known = true});

  /// The status.
  final String status;

  /// Its issues.
  final List<Issue> issues;

  /// Whether the pod defines this status.
  final bool known;
}

/// Board columns for [q] (PRD UX-3): one per pod status in workflow order (every pod's, for a list over all pods), then
/// any unknown statuses (TDP §5).
List<BoardColumn> boardColumns(Workspace ws, IssueQuery q, DateTime now) {
  final issues = [
    for (final r in listRows(ws, q.copyWith(groupBy: GroupBy.none, hideClosed: false), now))
      if (r is IssueRow) r.issue,
  ];
  final podKey = q.project != null ? ws.project(q.project!)?.podKey : q.pod;
  // Over the workspace: its own statuses, then each pod's, in workflow order, once.
  final statuses = podKey == null
      ? {
          ...ws.noPod.statuses,
          for (final t in ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name))) ...t.statuses,
        }.toList()
      : ws.pod(podKey)?.statuses ?? const <String>[];
  final unknown = {
    for (final i in issues)
      if (!statuses.contains(i.status)) i.status,
  }.toList()..sort();
  return [
    for (final s in statuses)
      BoardColumn(s, [
        for (final i in issues)
          if (i.status == s) i,
      ]),
    for (final s in unknown)
      BoardColumn(s, [
        for (final i in issues)
          if (i.status == s) i,
      ], known: false),
  ];
}
