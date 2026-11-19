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

  /// One flat list.
  none,
}

/// Which issues a list shows and how (PRD UX-2, UX-4).
class IssueQuery {
  /// Creates a query.
  const IssueQuery({
    this.project,
    this.milestone,
    this.triagePod,
    this.pod,
    this.excludeStatuses = const {},
    this.groupBy = GroupBy.status,
    this.text = '',
    this.ready = false,
    this.blocked = false,
    this.claimed = false,
    this.waitingOn,
    this.board = false,
    this.hideClosed = false,
    this.triageStatusOnly = false,
    this.statuses,
  });

  /// Show columns by status instead of a list (PRD UX-3).
  final bool board;

  /// Leave out Done and Canceled issues (lists start this way; the board always shows them).
  final bool hideClosed;

  /// In a pod's Triage, only issues in the Triage status (when the pod has that status).
  final bool triageStatusOnly;

  /// Only issues in these statuses (Needs attention: In Review).
  final Set<String>? statuses;

  /// Only this project.
  final String? project;

  /// Only this milestone of [project].
  final String? milestone;

  /// Only this pod's Triage.
  final String? triagePod;

  /// Only this pod's issues: its projects' and its Triage's.
  final String? pod;

  /// Leave out issues in these statuses (a pod's Issues: Triage).
  final Set<String> excludeStatuses;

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

  /// Only issues waiting on this member.
  final String? waitingOn;

  /// A copy with some fields changed (pass [clearWaiting] to drop [waitingOn]).
  IssueQuery copyWith({
    GroupBy? groupBy,
    String? text,
    bool? ready,
    bool? blocked,
    bool? claimed,
    String? waitingOn,
    bool clearWaiting = false,
    bool? board,
    bool? hideClosed,
    bool? triageStatusOnly,
  }) => IssueQuery(
    project: project,
    milestone: milestone,
    triagePod: triagePod,
    pod: pod,
    excludeStatuses: excludeStatuses,
    groupBy: groupBy ?? this.groupBy,
    text: text ?? this.text,
    ready: ready ?? this.ready,
    blocked: blocked ?? this.blocked,
    claimed: claimed ?? this.claimed,
    waitingOn: clearWaiting ? null : (waitingOn ?? this.waitingOn),
    board: board ?? this.board,
    hideClosed: hideClosed ?? this.hideClosed,
    triageStatusOnly: triageStatusOnly ?? this.triageStatusOnly,
    statuses: statuses,
  );
}

/// The statuses a list hides until asked (closed work).
const closedStatuses = {'Done', 'Canceled'};

/// What [GroupBy] reads as in the Group menu.
String groupLabel(GroupBy g) => switch (g) {
  GroupBy.status => 'Status',
  GroupBy.milestone => 'Milestone',
  GroupBy.priority => 'Priority',
  GroupBy.label => 'Label',
  GroupBy.parent => 'Parent epic',
  GroupBy.project => 'Project',
  GroupBy.pod => 'Pod',
  GroupBy.none => 'None',
};

/// A row of a list: a group header or an issue.
sealed class ListRow {
  const ListRow();
}

/// A group header with its issue count.
final class GroupRow extends ListRow {
  /// Creates a header.
  const GroupRow(this.label, this.count, {this.status, this.pod});

  /// The group's name.
  final String label;

  /// Issues in it.
  final int count;

  /// The status, when grouped by status (for the icon).
  final String? status;

  /// The pod's key, when grouped by pod (for its mark).
  final String? pod;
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

/// The rows for [q] over [ws] at [now], issues in work order within each group.
List<ListRow> listRows(Workspace ws, IssueQuery q, DateTime now) {
  final project = q.project == null ? null : ws.project(q.project!);
  var issues = project != null
      ? ws.index.workOrder(project, milestone: q.milestone)
      : (ws.issues.values
            .where(
              (i) =>
                  (q.triagePod == null || (i.inTriage && i.podKey == q.triagePod)) &&
                  (q.pod == null || i.podKey == q.pod),
            )
            .toList()
          ..sort((a, b) => a.podKey == b.podKey ? a.number.compareTo(b.number) : a.podKey.compareTo(b.podKey)));
  final text = q.text.trim().toLowerCase();
  issues = [
    for (final i in issues)
      if ((text.isEmpty || i.id.toLowerCase().contains(text) || i.title.toLowerCase().contains(text)) &&
          (!q.ready || isReady(ws, i, now)) &&
          (!q.blocked || isBlocked(ws, i)) &&
          (!q.claimed || isClaimLive(ws, i, now)) &&
          (q.waitingOn == null || i.waitingOn.contains(q.waitingOn)) &&
          (!q.hideClosed || !closedStatuses.contains(i.status)) &&
          (!q.triageStatusOnly || i.status == 'Triage' || !(ws.pod(i.podKey)?.statuses.contains('Triage') ?? false)) &&
          (q.statuses == null || q.statuses!.contains(i.status)) &&
          !q.excludeStatuses.contains(i.status))
        i,
  ];
  if (q.groupBy == GroupBy.none) return [for (final i in issues) IssueRow(i)];
  final groups = <String, List<Issue>>{};
  final order = <String, int>{};
  final statusOf = <String, String>{};
  final podOf = <String, String>{};
  void put(String key, int rank, Issue i, {String? status, String? pod}) {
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
        final p = i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.podKey);
        put(p == null ? 'No parent' : '${p.id} ${p.title}', p?.number ?? 1 << 20, i);
      case GroupBy.project:
        final p = i.projectId == null ? null : ws.project(i.projectId!);
        put(
          p == null ? '${ws.pod(i.podKey)?.name ?? i.podKey} · No project' : '${p.id} ${p.title}',
          p == null ? 1 << 20 : 0,
          i,
        );
      case GroupBy.pod:
        // By name, as the sidebar lists pods.
        put(ws.pod(i.podKey)?.name ?? i.podKey, 0, i, pod: i.podKey);
      case GroupBy.none:
        break;
    }
  }
  final keys = groups.keys.toList()
    ..sort((a, b) => order[a] != order[b] ? order[a]!.compareTo(order[b]!) : a.compareTo(b));
  return [
    for (final k in keys) ...[
      GroupRow(k, groups[k]!.length, status: statusOf[k], pod: podOf[k]),
      for (final i in groups[k]!) IssueRow(i),
    ],
  ];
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

/// Board columns for [q] (PRD UX-3): one per pod status in workflow order (every pod's, for a list over all pods), then any unknown statuses (TDP §5).
List<BoardColumn> boardColumns(Workspace ws, IssueQuery q, DateTime now) {
  final issues = [
    for (final r in listRows(ws, q.copyWith(groupBy: GroupBy.none, hideClosed: false, triageStatusOnly: false), now))
      if (r is IssueRow) r.issue,
  ];
  final podKey = q.project != null ? ws.project(q.project!)?.podKey : (q.triagePod ?? q.pod);
  // Over every pod: each pod's statuses, in workflow order, once.
  final statuses = podKey == null
      ? {for (final t in ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name))) ...t.statuses}.toList()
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
