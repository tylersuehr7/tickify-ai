import 'note.dart';

/// The workspace README's facts and whether TickifyAI may write (format/v1.md F-1, F-2; PRD WS-6, WS-7).
final class WorkspaceInfo {
  /// Creates the info.
  const WorkspaceInfo({
    this.title,
    this.format,
    required this.writable,
    this.notWritableReason,
    this.canInitialize = false,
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

  /// The document statuses of the workspace's Library (`document_statuses` in the README, F-1, F-39).
  final List<String> documentStatuses;

  /// Which of [documentStatuses] are final (`document_final_statuses` in the README, F-1, F-39).
  final List<String> documentFinalStatuses;
}

/// The project statuses a team has when its README names none (F-5 `project_statuses`).
const defaultProjectStatuses = ['Backlog', 'Scoping', 'In Progress', 'Completed', 'Live', 'Canceled'];

/// The milestone statuses a team has when its README names none (F-5 `milestone_statuses`, F-27).
const defaultMilestoneStatuses = ['Planned', 'In Progress', 'In Review', 'Done'];

/// The document statuses a team has when its README names none (F-5 `document_statuses`, F-39). The first is where a
/// document starts, and what one without a `status` is in.
const defaultDocumentStatuses = ['Draft', 'Rejected', 'Approved'];

/// The document statuses that are final when the README names none (F-5 `document_final_statuses`, F-39): of
/// these, the ones that are in the team's `document_statuses`.
const defaultDocumentFinalStatuses = ['Rejected', 'Approved'];

/// A team (F-5): a top-level folder whose README has `type: team`.
final class Team {
  /// Creates a team.
  const Team({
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
    this.milestoneStatuses = defaultMilestoneStatuses,
    this.documentStatuses = defaultDocumentStatuses,
    this.documentFinalStatuses = defaultDocumentFinalStatuses,
    this.issueTemplate,
  });

  /// Issue key, e.g. `TAI`.
  final String key;

  /// Display name.
  final String name;

  /// Top-level folder name.
  final String folder;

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

  /// The team README.
  final Note readme;

  /// The lead (first member), who authors bare Log lines (F-24).
  String? get lead => members.isEmpty ? null : members.first;

  /// Its projects' workflow, in order (`project_statuses`; [defaultProjectStatuses] when the README has none).
  final List<String> projectStatuses;

  /// Labels its projects can carry (`project_labels`), apart from its issues' [labels].
  final List<String> projectLabels;

  /// Its milestones' workflow, in order (`milestone_statuses`; [defaultMilestoneStatuses] when the README has none).
  final List<String> milestoneStatuses;

  /// Its documents' workflow, in order (`document_statuses`; [defaultDocumentStatuses] when the README has none).
  final List<String> documentStatuses;

  /// Which of [documentStatuses] are final (`document_final_statuses`): a document in one is read-only (F-39).
  final List<String> documentFinalStatuses;

  /// `Templates/Issue.md`: the template of its Triage issues and of each new project's issues, if it has one.
  final IssueTemplate? issueTemplate;
}

/// How a project property's values are read (F-9).
enum PropertyType {
  /// Free text.
  text,

  /// A number.
  number,

  /// A list of text.
  list,
}

/// One property defined by a project's issue template (F-9).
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

/// A project's `Templates/Issue.md`, read as schema (F-9).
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
  const Milestone({
    required this.id,
    required this.number,
    required this.title,
    required this.status,
    required this.note,
  });

  /// `M<n>`.
  final String id;

  /// `n`, for ordering.
  final int number;

  /// `M<n> Name`.
  final String title;

  /// One of the team's milestone statuses (`Planned`, `In Progress`, `In Review`, `Done` by default).
  final String? status;

  /// The note.
  final Note note;
}

/// A project (F-7).
final class Project {
  /// Creates a project.
  const Project({
    required this.id,
    required this.title,
    required this.folder,
    required this.teamKey,
    required this.status,
    required this.targetDate,
    required this.repos,
    required this.readme,
    required this.template,
    this.labels = const [],
    required this.milestones,
    required this.boardPath,
  });

  /// `P-<KEY>-###`.
  final String id;

  /// The name after the ID.
  final String title;

  /// Workspace-relative folder.
  final String folder;

  /// The owning team's key.
  final String teamKey;

  /// One of its team's project statuses.
  final String? status;

  /// Project labels (`labels`), from its team's project labels.
  final List<String> labels;

  /// `target_date`.
  final String? targetDate;

  /// `repos`.
  final List<String> repos;

  /// The project README.
  final Note readme;

  /// The issue template, if present.
  final IssueTemplate? template;

  /// Milestones by `M<n>`, in number order.
  final Map<String, Milestone> milestones;

  /// Path of `Board.base`, if present.
  final String? boardPath;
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
    required this.teamKey,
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

  /// The owning team's key.
  final String teamKey;

  /// The project's ID, or null for a Triage issue.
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

  /// `aliases` (old IDs after a cross-team move, F-12).
  final List<String> aliases;

  /// The parsed note.
  final Note note;

  /// Workspace-relative path.
  String get path => note.path;

  /// Whether it is in Triage.
  bool get inTriage => projectId == null;

  @override
  String toString() => 'Issue($id $status)';
}
