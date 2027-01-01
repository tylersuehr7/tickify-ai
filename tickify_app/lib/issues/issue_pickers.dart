import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/picker.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import 'issue_rules.dart';

/// The pickers the keyboard table opens (PRD ED-1, UX-9): key → property.
const pickerKeys = {
  'S': 'status',
  'P': 'priority',
  'L': 'labels',
  'M': 'milestone',
  'B': 'blocked_by',
  'Shift+P': 'parent',
  'W': 'waiting_on',
};

const _priorityNames = ['No priority', 'Urgent', 'High', 'Medium', 'Low'];

/// The picker for property [key] of [ids] (one issue, or a multi-selection edited as one `Batch`, PRD UX-9), or
/// null (with a notice) when it doesn't apply. Built-in properties get their own pickers; any other key is a template
/// property of a single issue, edited by its kind ([propertyKind]).
PickerSpec? pickerFor(WorkspaceRepository c, List<String> ids, String key) {
  final ws = c.workspace;
  if (ws == null || ids.isEmpty || ids.any((id) => ws.issue(id) == null)) return null;
  final first = ws.issue(ids.first)!;
  final many = ids.length > 1;
  PickerSpec? refuse(String why) {
    c.notice.value = Notice(why, error: true);
    return null;
  }

  // Issues of several pods (the workspace's Issues lists them together) share what every one of their pods has: the
  // statuses and labels they have in common. A milestone and a parent epic are a project's.
  final podKeys = {for (final id in ids) ws.issue(id)!.podKey};
  if (podKeys.length > 1 && (key == 'milestone' || key == 'parent')) {
    return refuse('The selected issues are in different pods');
  }
  final oneProject = ids.every((id) => ws.issue(id)!.projectId == first.projectId);
  final pod = ws.pod(first.podKey);
  List<String> shared(List<String> Function(Pod p) of) => [
    for (final v in pod == null ? const <String>[] : of(pod))
      if (podKeys.every((k) => ws.pod(k) != null && of(ws.pod(k)!).contains(v))) v,
  ];
  List<Issue> cur() => [for (final id in ids) c.workspace?.issue(id) ?? ws.issue(id)!];
  void run(List<Edit> edits) {
    final edit = asOneEdit(edits);
    if (edit != null) c.apply(edit);
  }

  void set(Object? v, Object? Function(Issue i) now) => run(setOnEach(cur(), key, v, now));
  void toggle(String item, bool Function(Issue i) has) => run(toggleOnEach(cur(), key, item, has));

  bool all(bool Function(Issue i) test) => cur().every(test);
  final title = many ? '${ids.length} issues' : ids.single;
  switch (key) {
    case 'status':
      return PickerSpec(
        title: 'Status · $title',
        items: () => [
          for (final s in shared((p) => p.statuses))
            PickerItem(s, s, leading: StatusIcon(s), checked: all((i) => i.status == s)),
        ],
        choose: (it) => set(it.id, (i) => i.status),
      );
    case 'priority':
      return PickerSpec(
        title: 'Priority · $title',
        items: () => [
          for (final (n, name) in _priorityNames.indexed)
            PickerItem('$n', name, leading: PriorityIcon(n), checked: all((i) => i.priority == n)),
        ],
        choose: (it) => set(int.parse(it.id), (i) => i.priority),
      );
    case 'milestone':
      if (!oneProject) {
        return refuse('The selected issues are in different projects, which have different milestones');
      }
      final project = first.projectId == null ? null : ws.project(first.projectId!);
      if (project == null) {
        return refuse(
          '${many ? 'These issues are' : '${first.id} is'} in no project, and milestones are a project\'s: move ${many ? 'them' : 'it'} to one first',
        );
      }
      return PickerSpec(
        title: 'Milestone · $title',
        items: () => [
          PickerItem('none', 'No milestone', checked: all((i) => i.milestone == null)),
          for (final m in project.milestones.values)
            PickerItem(m.id, m.title, checked: all((i) => i.milestone == m.id)),
        ],
        choose: (it) => set(it.id == 'none' ? null : it.id, (i) => i.milestone),
      );
    case 'parent':
      if (!oneProject) return refuse('The selected issues are in different projects, which have different epics');
      String? parentOf(Issue i) => i.parent == null ? null : ws.index.resolveIssue(i.parent!)?.id ?? i.parent;
      return PickerSpec(
        title: 'Parent epic · $title',
        items: () => [
          PickerItem('none', 'No parent', checked: all((i) => i.parent == null)),
          for (final e in parentEpics(ws, pod: first.podKey, project: first.projectId))
            if (!ids.contains(e.id))
              PickerItem(
                e.id,
                '${e.id} ${e.title}',
                leading: StatusIcon(e.status),
                checked: all((i) => parentOf(i) == e.id),
              ),
        ],
        choose: (it) => set(it.id == 'none' ? null : it.id, parentOf),
      );
    case 'labels':
      return PickerSpec(
        title: 'Labels · $title',
        multi: true,
        items: () => [
          for (final l in {
            ...shared((p) => p.labels),
            if (podKeys.length == 1)
              for (final i in cur()) ...i.labels,
          })
            PickerItem(l, l, checked: all((i) => i.labels.contains(l))),
        ],
        choose: (it) => toggle(it.id, (i) => i.labels.contains(it.id)),
      );
    case 'blocked_by':
      Set<String> blockers(Issue i) => {for (final b in c.workspace!.index.blockers(i)) b.id};
      return PickerSpec(
        title: 'Blocked by · $title',
        multi: true,
        items: () {
          // Any issue of the workspace can block (format/v2.md F-15): the issue's own pod first, then the others.
          int rank(Issue o) => o.podKey == first.podKey ? 0 : 1;
          final others = c.workspace!.issues.values.where((o) => !ids.contains(o.id)).toList()
            ..sort((a, b) {
              if (rank(a) != rank(b)) return rank(a).compareTo(rank(b));
              return a.podKey == b.podKey ? a.number.compareTo(b.number) : a.podKey.compareTo(b.podKey);
            });
          return [
            for (final o in others)
              PickerItem(
                o.id,
                '${o.id} ${o.title}',
                leading: StatusIcon(o.status),
                checked: all((i) => blockers(i).contains(o.id)),
              ),
          ];
        },
        choose: (it) => toggle(it.id, (i) => blockers(i).contains(it.id)),
      );
    case 'waiting_on':
      // A person or nobody: which person is not kept (`waiting_on: Human`).
      bool waits(Issue i) => i.waitingOn.isNotEmpty;
      return PickerSpec(
        title: 'Waiting on · $title',
        items: () => [
          PickerItem('none', 'None', checked: all((i) => !waits(i))),
          PickerItem(waitingOnHuman, waitingOnHuman, leading: const PersonIcon(), checked: all(waits)),
        ],
        choose: (it) => run([
          for (final i in cur())
            if (it.id == 'none' && waits(i))
              RemoveFromList(i.id, key, waitingOnHuman)
            else if (it.id != 'none' && !waits(i))
              AddToList(i.id, key, waitingOnHuman),
        ]),
      );
  }
  if (many) return refuse('$key can be edited on one issue at a time');
  return _templateProperty(c, first, key);
}

PickerSpec? _templateProperty(WorkspaceRepository c, Issue i, String key) {
  final ws = c.workspace!;
  final id = i.id;
  Issue cur() => c.workspace?.issue(id) ?? i;
  final kind = propertyKind(ws, i, key);
  String? apply(Object? v) {
    c.apply(SetProperty(id, key, v));
    return null;
  }

  final title = '$key · $id';
  final now = cur().note[key];
  switch (kind) {
    case PropertyKind.list:
      final pod = ws.pod(i.podKey);
      List<String> values() => [for (final v in (cur().note[key] as List?) ?? const []) '$v'];
      return PickerSpec(
        title: title,
        multi: true,
        placeholder: 'Filter, or type a new value and press Enter',
        items: () {
          final used = {
            for (final o in c.workspace!.issues.values.where((o) => o.podKey == i.podKey))
              if (o.note[key] case final List<Object?> l) ...l.map((v) => '$v'),
          };
          final cur = values();
          return [
            for (final v in {...cur, ...?pod?.members, ...?pod?.agents, ...used})
              PickerItem(v, v, checked: cur.contains(v)),
          ];
        },
        choose: (it) => c.apply(it.checked ? RemoveFromList(id, key, it.id) : AddToList(id, key, it.id)),
        freeText: (t) {
          c.apply(AddToList(id, key, t));
          return null;
        },
      );
    case PropertyKind.link:
      return PickerSpec(
        title: title,
        items: () => [
          PickerItem('none', 'Empty', checked: cur().note[key] == null),
          for (final o in ws.issues.values.where((o) => o.podKey == i.podKey && o.id != id))
            PickerItem(o.id, '${o.id} ${o.title}', leading: StatusIcon(o.status)),
        ],
        choose: (it) => apply(it.id == 'none' ? null : issueLink(it.id)),
      );
    case PropertyKind.number:
      return PickerSpec(
        title: title,
        placeholder: now == null ? 'A number' : 'A number (now $now); empty clears',
        items: () => [PickerItem('none', 'Empty', checked: cur().note[key] == null)],
        choose: (_) => apply(null),
        freeText: (t) {
          final n = num.tryParse(t);
          if (n == null) return '"$t" is not a number';
          return apply(n);
        },
      );
    case PropertyKind.date:
      return PickerSpec(
        title: title,
        placeholder: 'YYYY-MM-DD${now == null ? '' : ' (now $now)'}',
        items: () => [
          PickerItem('today', 'Today', detail: c.clock.today()),
          PickerItem('none', 'Empty', checked: cur().note[key] == null),
        ],
        choose: (it) => apply(it.id == 'today' ? c.clock.today() : null),
        freeText: (t) {
          if (!isoDate.hasMatch(t) || DateTime.tryParse(t) == null) return '"$t" is not a date (YYYY-MM-DD)';
          return apply(t);
        },
      );
    case PropertyKind.text:
      return PickerSpec(
        title: title,
        placeholder: now == null ? 'Text' : 'Text (now "$now")',
        items: () => [PickerItem('none', 'Empty', checked: cur().note[key] == null)],
        choose: (_) => apply(null),
        freeText: apply,
      );
  }
}
