/// Rules about issues in the app: where a new one goes from the current view, how a template property is edited,
/// and which columns a list has room for.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/markdown/note_body.dart';
import '../shell/nav.dart';

/// Where a new issue goes by default: the view's project and milestone, its pod's own issues, or (from a view of
/// the whole workspace) no pod at all: an issue can always be made, and moved once it is clear where it belongs
/// (PRD UX-7).
({String pod, String? project, String? milestone}) createDefaults(Workspace ws, NavTarget at) {
  Project? p(String id) => ws.project(id);
  switch (at) {
    case MilestoneTarget(:final project, :final milestone) when p(project) != null:
      return (pod: p(project)!.podKey, project: project, milestone: milestone);
    case ProjectTarget(:final project) when p(project) != null:
      return (pod: p(project)!.podKey, project: project, milestone: null);
    case PodIssuesTarget(:final pod) || PodProjectsTarget(:final pod) || LibraryTarget(pod: final String pod)
        when ws.pod(pod) != null:
      return (pod: pod, project: null, milestone: null);
    case IssueTarget(:final issue) when ws.issue(issue) != null:
      final i = ws.issue(issue)!;
      return (pod: i.podKey, project: i.projectId, milestone: i.milestone);
    default:
      return (pod: noPodKey, project: null, milestone: null);
  }
}

/// What the quick-add row of an issue list says before anything is typed: where the issue will be.
String quickAddPlaceholder(Workspace ws, String pod, {String? project, String? milestone}) {
  final p = project == null ? null : ws.project(project);
  if (p != null) {
    final m = p.milestones[milestone];
    return 'New issue in ${m?.title ?? p.title}';
  }
  return pod == noPodKey ? 'New issue' : 'New issue in ${ws.pod(pod)?.name ?? pod}';
}

/// Somewhere an issue can move to: a pod's own issues ([project] null; [pod] is [noPodKey] for no pod at all), or a
/// project.
typedef MoveDestination = ({String pod, String? project});

/// Where [i] can move, nearest first: the other projects of its pod, its pod's own issues, then every other pod
/// (its own issues, then its projects) by name, and last no pod at all. Never where it is now.
List<MoveDestination> moveDestinations(Workspace ws, Issue i) {
  final pods = ws.pods.values.toList()
    ..sort((a, b) {
      if (a.key == i.podKey || b.key == i.podKey) return a.key == b.key ? 0 : (a.key == i.podKey ? -1 : 1);
      return a.name.compareTo(b.name);
    });
  bool here(String pod, String? project) => pod == i.podKey && project == i.projectId;
  final out = <MoveDestination>[];
  for (final pod in pods) {
    final projects = [
      for (final p in ws.projects.values.toList()..sort((a, b) => a.id.compareTo(b.id)))
        if (p.podKey == pod.key && !here(pod.key, p.id)) (pod: pod.key, project: p.id),
    ];
    final own = here(pod.key, null) ? const <MoveDestination>[] : [(pod: pod.key, project: null)];
    // In its own pod a project is the likelier move; in another, the pod itself comes first.
    out.addAll(pod.key == i.podKey ? [...projects, ...own] : [...own, ...projects]);
  }
  if (!here(noPodKey, null)) out.add((pod: noPodKey, project: null));
  return out;
}

/// What a destination reads as: a project's ID and title, the pod's name and "No project", or "No pod".
String moveDestinationLabel(Workspace ws, MoveDestination d) {
  final p = d.project == null ? null : ws.project(d.project!);
  if (p != null) return '${p.id} ${p.title}';
  return d.pod == noPodKey ? 'No pod' : '${ws.pod(d.pod)?.name ?? d.pod} · No project';
}

/// What moving [i] to [d] does to it, in a sentence or two: within its pod the ID stays; in another it gets that
/// pod's next ID (format/v2.md F-12), and what the pod does not have is left behind (the core's [podMoveEffect]).
String moveEffect(Workspace ws, Issue i, MoveDestination d) {
  if (d.pod == i.podKey) return 'The ID stays; every link to it is rewritten.';
  final pod = ws.pod(d.pod);
  final where = d.pod == noPodKey ? 'In no pod' : 'In ${pod?.name ?? d.pod}';
  final parts = ['$where it becomes ${nextIssueId(ws, d.pod)}. Links follow, and ${i.id} still finds it.'];
  if (pod == null) return parts.single;
  final effect = podMoveEffect(i, pod);
  if (effect.fallsBackToTriage) {
    parts.add(
      'Its status becomes Triage: there is no "${i.status}" there.'
      '${effect.releasesClaim ? ' Its claim is released.' : ''}',
    );
  }
  if (effect.lostLabels.isNotEmpty) {
    final one = effect.lostLabels.length == 1;
    parts.add('${one ? 'The label' : 'Labels'} ${effect.lostLabels.join(', ')} ${one ? 'stays' : 'stay'} behind.');
  }
  return parts.join(' ');
}

/// The epics an issue of [project] in [pod] can have as its parent (format/v2.md F-15): those of its own project;
/// for an issue in no project ([project] null), the pod's own epics. The core refuses any other.
Iterable<Issue> parentEpics(Workspace ws, {required String pod, required String? project}) =>
    ws.issues.values.where((e) => e.type == IssueType.epic && e.podKey == pod && e.projectId == project);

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

/// Which of an issue list's optional columns a row [width] wide has room for. The title, the markers (blocked,
/// waiting, claimed) and Status always show; as a list narrows (beside the peek panel, in a document) the labels
/// give way first, then Criteria, then Milestone.
({bool labels, bool milestone, bool criteria}) issueListColumns(double width) =>
    (labels: width >= 760, criteria: width >= 620, milestone: width >= 540);

/// What each optional section of an issue is for, in a line (the Add section menu).
const sectionHints = {
  'Scope': 'What is in',
  'Out of scope': 'What is deliberately left out',
  'Docs': 'What to read first',
  'Acceptance criteria': 'How you\'ll know it is done',
  'Findings': 'What the research turned up',
  'Open questions': 'What was discovered and isn\'t decided yet',
};

/// What an empty section says, where "Add" and its name would not say enough.
const sectionPlaceholders = {'Description': 'What this is, and why it matters'};

/// Whether an issue without `## Acceptance criteria` can be given one from the app. Not yet: the core's
/// `AddCriterion` refuses an issue without the section and `SetSection` does not write criteria sections, so no edit
/// makes it. The page is ready for it (the section opens with its field focused); this turns it on.
const criteriaSectionCanBeAdded = false;

/// The optional sections [i] does not have yet, in their order (FORMAT F-22): what Add section offers. None for an
/// epic, whose sections are its own (Goal, Issues).
List<String> addableSections(Issue i, {bool criteria = criteriaSectionCanBeAdded}) {
  if (i.type == IssueType.epic) return const [];
  final has = {for (final s in i.note.sections) s.name};
  return [
    for (final s in optionalIssueSections)
      if (!has.contains(s) && (criteria || s != 'Acceptance criteria')) s,
  ];
}

/// One section of the issue page: its [heading] as shown and saved (null for text before the first heading), its
/// [text], and whether the file has it ([inFile] is false for an empty Description to fill in and for a section being
/// added).
typedef IssueBlock = ({String? heading, String text, bool inFile});

/// The sections of [i]'s page, in order: the file's own, with an old `## Why` as the Description, an empty
/// Description first when an issue has none, and [adding] (an optional section it lacks) where the file will have it.
List<IssueBlock> issueBlocks(Issue i, {String? adding}) {
  final description = descriptionSection(i.note)?.name;
  final blocks = <IssueBlock>[
    for (final (heading, text) in splitSections(noteBody(i.note)))
      (heading: heading != null && heading == description ? 'Description' : heading, text: text, inFile: true),
  ];
  // Where the file's first section is: text before it stays first.
  final first = blocks.isNotEmpty && blocks.first.heading == null ? 1 : 0;
  if (description == null && i.type != IssueType.epic) {
    blocks.insert(first, (heading: 'Description', text: '', inFile: false));
  }
  if (adding != null && optionalIssueSections.contains(adding) && !blocks.any((b) => b.heading == adding)) {
    // As the core places it: right after the last section that goes before it.
    const order = ['Description', ...optionalIssueSections];
    final before = blocks.lastIndexWhere((b) {
      final at = b.heading == null ? -1 : order.indexOf(b.heading!);
      return at >= 0 && at < order.indexOf(adding);
    });
    blocks.insert(before < 0 ? first : before + 1, (heading: adding, text: '', inFile: false));
  }
  return blocks;
}

/// The ID the issue known as [id] has in [ws], null when it is gone. An issue that moved to another pod has a new
/// ID and keeps the old one as an alias (format/v2.md F-12), so it is found by either. Undoing that move takes the new
/// ID away again: [before], the workspace as it was, still says which ID it had.
String? issueIdNow(Workspace ws, Workspace? before, String id) {
  final found = ws.index.resolveIssue(id);
  if (found != null) return found.id;
  for (final was in before?.issue(id)?.aliases.reversed ?? const <String>[]) {
    if (ws.issue(was) != null) return was;
  }
  return null;
}
