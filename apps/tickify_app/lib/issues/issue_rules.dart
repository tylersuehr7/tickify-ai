/// Rules about issues: their sections, where a new one goes, how template properties are edited, and bulk edits.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../shell/nav.dart';

/// A criteria section's other text: [text] without its criterion lines and their indented continuations.
String withoutCriteria(String text) {
  final out = <String>[];
  var inCriterion = false;
  for (final l in text.split('\n')) {
    if (RegExp(r'^\s*[-*+] \[[ xX]\]').hasMatch(l)) {
      inCriterion = true;
      continue;
    }
    if (inCriterion && l.startsWith(RegExp(r'\s{2,}\S'))) continue;
    inCriterion = false;
    out.add(l);
  }
  return out.join('\n');
}

/// The body split at `## ` headings (outside fences): (heading or null for the text before the first, its text).
List<(String?, String)> splitSections(String body) {
  final out = <(String?, String)>[];
  String? heading;
  var lines = <String>[];
  String? fence;
  for (final l in body.split('\n')) {
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('## ')) {
      out.add((heading, lines.join('\n')));
      heading = l.substring(3).trim();
      lines = [];
      continue;
    }
    lines.add(l);
  }
  out.add((heading, lines.join('\n')));
  return out;
}

/// Where a new issue goes by default: the view's project and milestone, or its team's Triage (PRD UX-7).
({String team, String? project, String? milestone}) createDefaults(Workspace ws, NavTarget at) {
  Project? p(String id) => ws.project(id);
  switch (at) {
    case MilestoneTarget(:final project, :final milestone) when p(project) != null:
      return (team: p(project)!.teamKey, project: project, milestone: milestone);
    case ProjectTarget(:final project) when p(project) != null:
      return (team: p(project)!.teamKey, project: project, milestone: null);
    case TriageTarget(:final team):
      return (team: team, project: null, milestone: null);
    case TeamIssuesTarget(:final team) when ws.team(team) != null:
      final first = ws.projects.values.where((p) => p.teamKey == team).firstOrNull;
      return (team: team, project: first?.id, milestone: null);
    case IssueTarget(:final issue) when ws.issue(issue) != null:
      final i = ws.issue(issue)!;
      return (team: i.teamKey, project: i.projectId, milestone: i.milestone);
    default:
      final first = ws.projects.values.firstOrNull;
      return first != null
          ? (team: first.teamKey, project: first.id, milestone: null)
          : (team: ws.teams.keys.first, project: null, milestone: null);
  }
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
  if (s == 'YYYY-MM-DD' || isoDate.hasMatch(s)) return PropertyKind.date;
  if (s.startsWith('[[')) return PropertyKind.link;
  return PropertyKind.text;
}

/// The edits that set [key] to [value] on each of [issues] whose current value ([now]) differs.
List<Edit> setOnEach(List<Issue> issues, String key, Object? value, Object? Function(Issue i) now) => [
  for (final i in issues)
    if (now(i) != value) SetProperty(i.id, key, value),
];

/// The edits that toggle [item] in list [key] of [issues]: removed from all when every issue [has] it, else added to
/// the ones that don't.
List<Edit> toggleOnEach(List<Issue> issues, String key, String item, bool Function(Issue i) has) {
  final everyone = issues.every(has);
  return [
    for (final i in issues)
      if (everyone) RemoveFromList(i.id, key, item) else if (!has(i)) AddToList(i.id, key, item),
  ];
}

/// [edits] as one edit to apply: none, the one, or a [Batch] (one undo step, PRD UX-9).
Edit? asOneEdit(List<Edit> edits) => switch (edits.length) {
  0 => null,
  1 => edits.single,
  _ => Batch(edits),
};
