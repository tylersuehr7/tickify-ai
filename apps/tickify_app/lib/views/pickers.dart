import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/widgets.dart';
import '../state/controller.dart';
import 'picker.dart';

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
PickerSpec? pickerFor(WorkspaceController c, List<String> ids, String key) {
  final ws = c.workspace;
  if (ws == null || ids.isEmpty || ids.any((id) => ws.issue(id) == null)) return null;
  final first = ws.issue(ids.first)!;
  final many = ids.length > 1;
  PickerSpec? refuse(String why) {
    c.notice.value = Notice(why, error: true);
    return null;
  }

  if (ids.any((id) => ws.issue(id)!.teamKey != first.teamKey)) {
    return refuse('The selected issues are in different teams');
  }
  final team = ws.team(first.teamKey);
  List<Issue> cur() => [for (final id in ids) c.workspace?.issue(id) ?? ws.issue(id)!];
  void run(List<Edit> edits) {
    if (edits.isEmpty) return;
    c.apply(edits.length == 1 ? edits.single : Batch(edits));
  }

  /// Sets a single-valued property on every issue whose value differs.
  void set(Object? v, Object? Function(Issue i) now) => run([
    for (final i in cur())
      if (now(i) != v) SetProperty(i.id, key, v),
  ]);

  /// Toggles a list item: removes it from all when all have it, else adds it to those that don't.
  void toggle(String item, bool Function(Issue i) has) {
    final all = cur();
    final everyone = all.every(has);
    run([
      for (final i in all)
        if (everyone) RemoveFromList(i.id, key, item) else if (!has(i)) AddToList(i.id, key, item),
    ]);
  }

  bool all(bool Function(Issue i) test) => cur().every(test);
  final title = many ? '${ids.length} issues' : ids.single;
  switch (key) {
    case 'status':
      return PickerSpec(
        title: 'Status · $title',
        items: () => [
          for (final s in team?.statuses ?? const <String>[])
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
      if (ids.any((id) => ws.issue(id)!.projectId != first.projectId)) {
        return refuse('The selected issues are in different projects, which have different milestones');
      }
      final project = first.projectId == null ? null : ws.project(first.projectId!);
      if (project == null) {
        return refuse(
          '${many ? 'These issues are' : '${first.id} is'} in Triage, which has no milestones: move ${many ? 'them' : 'it'} to a project first',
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
      String? parentOf(Issue i) =>
          i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.teamKey)?.id ?? i.parent;
      return PickerSpec(
        title: 'Parent epic · $title',
        items: () => [
          PickerItem('none', 'No parent', checked: all((i) => i.parent == null)),
          for (final e in ws.issues.values.where(
            (e) => e.teamKey == first.teamKey && e.type == IssueType.epic && !ids.contains(e.id),
          ))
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
          for (final l in {...?team?.labels, for (final i in cur()) ...i.labels})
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
          final others =
              c.workspace!.issues.values.where((o) => o.teamKey == first.teamKey && !ids.contains(o.id)).toList()
                ..sort((a, b) => a.number.compareTo(b.number));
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
      return PickerSpec(
        title: 'Waiting on · $title',
        multi: true,
        items: () => [
          for (final p in {...?team?.members, ...?team?.agents, for (final i in cur()) ...i.waitingOn})
            PickerItem(
              p,
              p,
              detail: (team?.agents.contains(p) ?? false) ? 'agent' : null,
              checked: all((i) => i.waitingOn.contains(p)),
            ),
        ],
        choose: (it) => toggle(it.id, (i) => i.waitingOn.contains(it.id)),
      );
  }
  if (many) return refuse('$key can be edited on one issue at a time');
  return _templateProperty(c, first, key);
}

/// How a template property is edited (PRD ED-1, WS-5): format v1 infers text, number and list from the template;
/// dates and links are text that looks like one, and list pickers suggest people.
enum PropertyKind {
  /// Free text.
  text,

  /// A number.
  number,

  /// `YYYY-MM-DD`.
  date,

  /// A wikilink to an issue.
  link,

  /// A list: people and values already used for the key are suggested; anything can be added.
  list,
}

final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// The kind of template property [key] in [i]'s project, from its value, the template's, or the team's other issues.
PropertyKind propertyKind(Workspace ws, Issue i, String key) {
  final spec = (i.projectId == null ? null : ws.project(i.projectId!)?.template)?.properties
      .where((p) => p.key == key)
      .firstOrNull;
  final current = i.note[key];
  // The value here, else the template's, else the first one another issue of the team has.
  final sample =
      current ??
      spec?.defaultValue ??
      ws.issues.values.where((o) => o.teamKey == i.teamKey).map((o) => o.note[key]).nonNulls.firstOrNull;
  if (spec?.type == PropertyType.list || sample is List) return PropertyKind.list;
  if (spec?.type == PropertyType.number || sample is num) return PropertyKind.number;
  final s = '${sample ?? ''}';
  if (s == 'YYYY-MM-DD' || _date.hasMatch(s)) return PropertyKind.date;
  if (s.startsWith('[[')) return PropertyKind.link;
  return PropertyKind.text;
}

PickerSpec? _templateProperty(WorkspaceController c, Issue i, String key) {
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
      final team = ws.team(i.teamKey);
      List<String> values() => [for (final v in (cur().note[key] as List?) ?? const []) '$v'];
      return PickerSpec(
        title: title,
        multi: true,
        placeholder: 'Filter, or type a new value and press Enter',
        items: () {
          final used = {
            for (final o in c.workspace!.issues.values.where((o) => o.teamKey == i.teamKey))
              if (o.note[key] case final List<Object?> l) ...l.map((v) => '$v'),
          };
          final cur = values();
          return [
            for (final v in {...cur, ...?team?.members, ...?team?.agents, ...used})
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
          for (final o in ws.issues.values.where((o) => o.teamKey == i.teamKey && o.id != id))
            PickerItem(o.id, '${o.id} ${o.title}', leading: StatusIcon(o.status)),
        ],
        choose: (it) => apply(it.id == 'none' ? null : issueLink(it.id, ws.issue(it.id)!.title)),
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
          if (!_date.hasMatch(t) || DateTime.tryParse(t) == null) return '"$t" is not a date (YYYY-MM-DD)';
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

/// Wraps [child] so a click opens [key]'s picker for [issue] (through the shell's [ShellPickers]).
Widget editable(BuildContext context, String issue, String key, Widget child) {
  final open = ShellPickers.of(context);
  if (open == null) return child;
  return GestureDetector(
    key: ValueKey('edit-$key'),
    behavior: HitTestBehavior.opaque,
    onTap: () => open(issue, key),
    child: MouseRegion(cursor: SystemMouseCursors.click, child: child),
  );
}

/// Gives views a way to open a picker in the shell.
class ShellPickers extends InheritedWidget {
  /// Creates the scope.
  const ShellPickers({super.key, required this.open, required super.child});

  /// Opens property [key]'s picker for [issue].
  final void Function(String issue, String key) open;

  /// The nearest opener, if inside a shell.
  static void Function(String issue, String key)? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellPickers>()?.open;

  @override
  bool updateShouldNotify(ShellPickers old) => false;
}
