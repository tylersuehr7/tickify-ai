/// Rules about issues in the app: where a new one goes from the current view, how a template property is edited,
/// and which columns a list has room for.
library;

import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/markdown/note_body.dart';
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
/// epic, whose sections are its own (Goal, Exit criteria, Issues).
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
