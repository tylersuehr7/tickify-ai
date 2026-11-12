/// Rules about issues in the app: where a new one goes from the current view, and how a template property is edited.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../shell/nav.dart';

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
