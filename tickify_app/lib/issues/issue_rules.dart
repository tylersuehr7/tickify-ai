/// Rules about issues in the app: where a new one goes from the current view, and how a template property is edited.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../shell/nav.dart';

/// Where a new issue goes by default: the view's project and milestone, or its pod's Triage (PRD UX-7).
({String pod, String? project, String? milestone}) createDefaults(Workspace ws, NavTarget at) {
  Project? p(String id) => ws.project(id);
  switch (at) {
    case MilestoneTarget(:final project, :final milestone) when p(project) != null:
      return (pod: p(project)!.podKey, project: project, milestone: milestone);
    case ProjectTarget(:final project) when p(project) != null:
      return (pod: p(project)!.podKey, project: project, milestone: null);
    case TriageTarget(:final pod):
      return (pod: pod, project: null, milestone: null);
    case PodIssuesTarget(:final pod) when ws.pod(pod) != null:
      final first = ws.projects.values.where((p) => p.podKey == pod).firstOrNull;
      return (pod: pod, project: first?.id, milestone: null);
    case IssueTarget(:final issue) when ws.issue(issue) != null:
      final i = ws.issue(issue)!;
      return (pod: i.podKey, project: i.projectId, milestone: i.milestone);
    default:
      final first = ws.projects.values.firstOrNull;
      return first != null
          ? (pod: first.podKey, project: first.id, milestone: null)
          : (pod: ws.pods.keys.first, project: null, milestone: null);
  }
}

/// Whether a new issue made from [at] starts with no pod chosen: a view over every pod implies none, so the dialog
/// asks.
bool createAsksForPod(NavTarget at) => at is AllTriageTarget || at is AllIssuesTarget;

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

/// The kind of template property [key] in [i]'s project, from its value, the template's, or the pod's other issues.
PropertyKind propertyKind(Workspace ws, Issue i, String key) {
  final spec = (i.projectId == null ? null : ws.project(i.projectId!)?.template)?.properties
      .where((p) => p.key == key)
      .firstOrNull;
  final current = i.note[key];
  // The value here, else the template's, else the first one another issue of the pod has.
  final sample =
      current ??
      spec?.defaultValue ??
      ws.issues.values.where((o) => o.podKey == i.podKey).map((o) => o.note[key]).nonNulls.firstOrNull;
  if (spec?.type == PropertyType.list || sample is List) return PropertyKind.list;
  if (spec?.type == PropertyType.number || sample is num) return PropertyKind.number;
  final s = '${sample ?? ''}';
  if (s == 'YYYY-MM-DD' || isoDate.hasMatch(s)) return PropertyKind.date;
  if (s.startsWith('[[')) return PropertyKind.link;
  return PropertyKind.text;
}
