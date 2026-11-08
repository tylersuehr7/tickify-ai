import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../state/controller.dart';
import '../ui/widgets.dart';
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

/// The picker for property [key] of issue [id], or null (with a notice) when it doesn't apply. Built-in properties
/// get their own pickers; any other key is a template property, edited by its kind ([propertyKind]).
PickerSpec? pickerFor(WorkspaceController c, String id, String key) {
  final ws = c.workspace;
  final i = ws?.issue(id);
  if (ws == null || i == null) return null;
  final team = ws.team(i.teamKey);
  final project = i.projectId == null ? null : ws.project(i.projectId!);
  Issue cur() => c.workspace?.issue(id) ?? i;
  void set(Object? v) => c.apply(SetProperty(id, key, v));
  void toggle(String item, bool on) => c.apply(on ? RemoveFromList(id, key, item) : AddToList(id, key, item));
  String title(String what) => '$what · $id';
  switch (key) {
    case 'status':
      return PickerSpec(
        title: title('Status'),
        items: () => [
          for (final s in team?.statuses ?? const <String>[])
            PickerItem(s, s, leading: StatusIcon(s), checked: cur().status == s),
        ],
        choose: (it) => set(it.id),
      );
    case 'priority':
      return PickerSpec(
        title: title('Priority'),
        items: () => [
          for (final (n, name) in _priorityNames.indexed)
            PickerItem('$n', name, leading: PriorityIcon(n), checked: cur().priority == n),
        ],
        choose: (it) => set(int.parse(it.id)),
      );
    case 'milestone':
      if (project == null) {
        c.notice.value = Notice('$id is in Triage, which has no milestones: move it to a project first', error: true);
        return null;
      }
      return PickerSpec(
        title: title('Milestone'),
        items: () => [
          PickerItem('none', 'No milestone', checked: cur().milestone == null),
          for (final m in project.milestones.values) PickerItem(m.id, m.title, checked: cur().milestone == m.id),
        ],
        choose: (it) => set(it.id == 'none' ? null : it.id),
      );
    case 'parent':
      final parentId = ws.index.resolveIssue(cur().parent ?? '', i.teamKey)?.id;
      return PickerSpec(
        title: title('Parent epic'),
        items: () => [
          PickerItem('none', 'No parent', checked: cur().parent == null),
          for (final e in ws.issues.values.where(
            (e) => e.teamKey == i.teamKey && e.type == IssueType.epic && e.id != id,
          ))
            PickerItem(e.id, '${e.id} ${e.title}', leading: StatusIcon(e.status), checked: e.id == parentId),
        ],
        choose: (it) => set(it.id == 'none' ? null : it.id),
      );
    case 'labels':
      return PickerSpec(
        title: title('Labels'),
        multi: true,
        items: () => [
          for (final l in {...?team?.labels, ...cur().labels}) PickerItem(l, l, checked: cur().labels.contains(l)),
        ],
        choose: (it) => toggle(it.id, it.checked),
      );
    case 'blocked_by':
      return PickerSpec(
        title: title('Blocked by'),
        multi: true,
        items: () {
          final now = c.workspace!;
          final blockers = {for (final b in now.index.blockers(cur())) b.id};
          final others = now.issues.values.where((o) => o.teamKey == i.teamKey && o.id != id).toList()
            ..sort((a, b) => a.number.compareTo(b.number));
          return [
            for (final o in others)
              PickerItem(o.id, '${o.id} ${o.title}', leading: StatusIcon(o.status), checked: blockers.contains(o.id)),
          ];
        },
        choose: (it) => toggle(it.id, it.checked),
      );
    case 'waiting_on':
      return PickerSpec(
        title: title('Waiting on'),
        multi: true,
        items: () => [
          for (final p in {...?team?.members, ...?team?.agents, ...cur().waitingOn})
            PickerItem(
              p,
              p,
              detail: (team?.agents.contains(p) ?? false) ? 'agent' : null,
              checked: cur().waitingOn.contains(p),
            ),
        ],
        choose: (it) => toggle(it.id, it.checked),
      );
  }
  return _templateProperty(c, i, key);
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
