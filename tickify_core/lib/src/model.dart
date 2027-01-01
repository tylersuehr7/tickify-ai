import 'note.dart';

/// The workspace README's facts and whether TickifyAI may write (format/v2.md F-1, F-2; PRD WS-6, WS-7).
final class WorkspaceInfo {
  /// Creates the info.
  const WorkspaceInfo({
    this.title,
    this.format,
    required this.writable,
    this.notWritableReason,
    this.canInitialize = false,
    this.canConvert = false,
    this.documentStatuses = defaultDocumentStatuses,
    this.documentFinalStatuses = defaultDocumentFinalStatuses,
  });

  /// `title` from the README.
  final String? title;

  /// `format` from the README.
  final int? format;

  /// Whether TickifyAI may write anywhere in this workspace.
  final bool writable;

  /// Why not, when [writable] is false.
  final String? notWritableReason;

  /// Whether `InitWorkspace` can make this folder a workspace: it has no workspace README, or one without a format.
  final bool canInitialize;

  /// Whether this is an older format that `convertWorkspace` (`tickify migrate`) turns into the current one. Such
  /// a workspace is read-only, and nothing in it is read as pods, projects or issues until it is converted.
  final bool canConvert;

  /// The document statuses of the workspace's Library (`document_statuses` in the README, F-1, F-34).
  final List<String> documentStatuses;

  /// Which of [documentStatuses] are final (`document_final_statuses` in the README, F-1, F-34).
  final List<String> documentFinalStatuses;
}

/// The workflow a new pod starts with (F-5), and that of the issues in no pod when the workspace README names none
/// (F-1). Triage comes first: an issue in no project starts in it, for a person to sort (F-10).
const defaultPodStatuses = ['Triage', 'Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled'];

/// The project statuses a pod has when its README names none (F-5 `project_statuses`).
const defaultProjectStatuses = ['Backlog', 'Scoping', 'In Progress', 'Completed', 'Live', 'Canceled'];

/// Who an issue waits on when it waits on a person (F-13 `waiting_on`), and who a Log line by a person is by (F-24):
/// people are not told apart.
const waitingOnHuman = 'Human';

/// The prose sections an issue may have besides its Description, in the order they go (F-22). Each is optional:
/// added when first written, removed when emptied.
const optionalIssueSections = ['Scope', 'Out of scope', 'Docs', 'Acceptance criteria', 'Findings', 'Open questions'];

/// What a milestone's status can be (F-27). It is never written: it follows from the milestone's issues
/// (`milestoneStatus`).
const milestoneStatuses = ['Planned', 'In Progress', 'Done', 'Canceled'];

/// The document statuses a pod has when its README names none (F-5 `document_statuses`, F-34). The first is where a
/// document starts, and what one without a `status` is in.
const defaultDocumentStatuses = ['Draft', 'Rejected', 'Approved'];

/// The document statuses that are final when the README names none (F-5 `document_final_statuses`, F-34): of
/// these, the ones that are in the pod's `document_statuses`.
const defaultDocumentFinalStatuses = ['Rejected', 'Approved'];

/// The key of the issues that are in no pod (F-10, F-12): their IDs are `NOPOD-###`, and their workflow is the
/// workspace's own. No pod has this key.
const noPodKey = 'NOPOD';

/// A pod (F-5): a folder in `Pods/` whose README has `type: pod`. The workspace itself is read as one too
/// (`Workspace.noPod`, key [noPodKey]) for the issues that are in no pod: their statuses, labels and rules are in
/// the workspace README.
final class Pod {
  /// Creates a pod.
  const Pod({
    required this.key,
    required this.name,
    required this.folder,
    required this.format,
    required this.statuses,
    required this.resolvesBlockers,
    required this.agentForbiddenStatuses,
    required this.claimTtlHours,
    required this.labels,
    required this.members,
    required this.agents,
    required this.readme,
    this.projectStatuses = defaultProjectStatuses,
    this.projectLabels = const [],
    this.documentStatuses = defaultDocumentStatuses,
    this.documentFinalStatuses = defaultDocumentFinalStatuses,
    this.issueTemplate,
  });

  /// Issue key, e.g. `TAI`.
  final String key;

  /// Display name.
  final String name;

  /// Its folder, `Pods/<ID>`; empty for the workspace's own ([isWorkspace]).
  final String folder;

  /// Whether this is the workspace itself, for the issues in no pod, and not a pod.
  bool get isWorkspace => key == noPodKey;

  /// Whose something is, in a message: `ORB's` for a pod, `the workspace's` for the issues in no pod (never
  /// `NOPOD's`: that key is only for IDs).
  String get possessive => isWorkspace ? "the workspace's" : "$key's";

  /// Where its issues in no project are: `Pods/<ID>/Issues`, or `Issues` for the workspace's own (F-3).
  String get issuesFolder => folder.isEmpty ? 'Issues' : '$folder/Issues';

  /// `format` from the README.
  final int? format;

  /// Workflow order.
  final List<String> statuses;

  /// Statuses that resolve a blocker (default `In Review`, `Done`, `Canceled`).
  final List<String> resolvesBlockers;

  /// Statuses agents may not set (default `Done`).
  final List<String> agentForbiddenStatuses;

  /// Claim lifetime in hours (default 8).
  final num claimTtlHours;

  /// Allowed labels.
  final List<String> labels;

  /// Human members; the first is the lead.
  final List<String> members;

  /// Agents.
  final List<String> agents;

  /// The pod README.
  final Note readme;

  /// The lead (first member), who authors bare Log lines (F-24).
  String? get lead => members.isEmpty ? null : members.first;

  /// Its projects' workflow, in order (`project_statuses`; [defaultProjectStatuses] when the README has none).
  final List<String> projectStatuses;

  /// Labels its projects can carry (`project_labels`), apart from its issues' [labels].
  final List<String> projectLabels;

  /// Its documents' workflow, in order (`document_statuses`; [defaultDocumentStatuses] when the README has none).
  final List<String> documentStatuses;

  /// Which of [documentStatuses] are final (`document_final_statuses`): a document in one is read-only (F-34).
  final List<String> documentFinalStatuses;

  /// The workspace's issue template (`.templates/Issue.md`, F-7), if it has one: the same for every pod.
  final IssueTemplate? issueTemplate;
}

/// How a project property's values are read (F-8).
enum PropertyType {
  /// Free text.
  text,

  /// A number.
  number,

  /// A list of text.
  list,
}

/// One property defined by a project's issue template (F-8).
final class PropertySpec {
  /// Creates a spec.
  const PropertySpec(this.key, this.type, this.defaultValue);

  /// The frontmatter key.
  final String key;

  /// How values are read.
  final PropertyType type;

  /// The template's value (placeholders included).
  final Object? defaultValue;
}

/// The workspace's `.templates/Issue.md`, read as schema (F-8).
final class IssueTemplate {
  /// Creates a template.
  const IssueTemplate(this.path, this.properties, this.body);

  /// Workspace-relative path.
  final String path;

  /// Properties in template order (`schema` excluded).
  final List<PropertySpec> properties;

  /// The text after the frontmatter: the starting body of a new issue.
  final String body;

  /// The spec for [key], or null.
  PropertySpec? operator [](String key) {
    for (final p in properties) {
      if (p.key == key) return p;
    }
    return null;
  }
}

/// A milestone note (F-27).
final class Milestone {
  /// Creates a milestone.
  const Milestone({required this.id, required this.number, required this.title, required this.note});

  /// `M<n>`.
  final String id;

  /// `n`, for ordering.
  final int number;

  /// `M<n> Name`.
  final String title;

  /// The note.
  final Note note;
}

/// A project (F-6).
final class Project {
  /// Creates a project.
  const Project({
    required this.id,
    required this.title,
    required this.folder,
    required this.podKey,
    required this.status,
    required this.targetDate,
    required this.repos,
    required this.readme,
    required this.template,
    this.labels = const [],
    required this.milestones,
  });

  /// `P-<KEY>-###`.
  final String id;

  /// The name after the ID.
  final String title;

  /// Workspace-relative folder.
  final String folder;

  /// The owning pod's key.
  final String podKey;

  /// One of its pod's project statuses.
  final String? status;

  /// Project labels (`labels`), from its pod's project labels.
  final List<String> labels;

  /// `target_date`.
  final String? targetDate;

  /// `repos`.
  final List<String> repos;

  /// The project README.
  final Note readme;

  /// The workspace's issue template (F-7), if it has one: the same for every project.
  final IssueTemplate? template;

  /// Milestones by `M<n>`, in number order.
  final Map<String, Milestone> milestones;
}

/// `issue` or `epic` (F-16).
enum IssueType {
  /// A regular issue (also `type: ticket`, F-36).
  issue,

  /// An epic.
  epic,
}

/// A claim on an issue (F-18).
final class Claim {
  /// Creates a claim.
  const Claim(this.by, this.atRaw, this.at);

  /// `<agent>/<session>`.
  final String by;

  /// `claimed_at` as written.
  final String atRaw;

  /// `claimed_at` parsed, or null if unparseable.
  final DateTime? at;
}

/// An issue (F-13).
final class Issue {
  /// Creates an issue.
  const Issue({
    required this.id,
    required this.number,
    required this.podKey,
    required this.projectId,
    required this.title,
    required this.type,
    required this.status,
    required this.milestone,
    required this.priority,
    required this.labels,
    required this.blockedBy,
    required this.parent,
    required this.waitingOn,
    required this.claim,
    required this.aliases,
    required this.note,
  });

  /// `<KEY>-###`.
  final String id;

  /// The number after the key.
  final int number;

  /// The owning pod's key; [noPodKey] for an issue in no pod.
  final String podKey;

  /// The project's ID, or null for an issue in no project.
  final String? projectId;

  /// `title`.
  final String title;

  /// `issue` or `epic`.
  final IssueType type;

  /// `status`.
  final String status;

  /// `M<n>`, or null.
  final String? milestone;

  /// 0–4; 0 (None) sorts last (F-17).
  final int priority;

  /// `labels`.
  final List<String> labels;

  /// `blocked_by` links as written.
  final List<String> blockedBy;

  /// `parent` link as written, or null.
  final String? parent;

  /// `waiting_on`.
  final List<String> waitingOn;

  /// The claim, or null.
  final Claim? claim;

  /// `aliases` (old IDs after a cross-pod move, F-12).
  final List<String> aliases;

  /// The parsed note.
  final Note note;

  /// Workspace-relative path.
  String get path => note.path;

  /// Whether it is in Triage.
  bool get inTriage => status == 'Triage';

  /// Whether it is closed work: Done or Canceled, the two closing statuses every pod has (F-5).
  bool get isClosed => status == 'Done' || status == 'Canceled';

  @override
  String toString() => 'Issue($id $status)';
}
