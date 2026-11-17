import 'board.dart';
import 'format.dart';
import 'io.dart';
import 'links.dart';
import 'model.dart';
import 'note.dart';
import 'parse.dart';
import 'problem.dart';
import 'recurrence.dart';
import 'rules.dart';
import 'text.dart';
import 'workspace.dart';

/// Time, injected (TDP TD-17). Dates and `claimed_at` are written in the clock's UTC offset.
final class Clock {
  /// The system clock, in the machine's time zone.
  Clock.system() : this._(null, null);

  /// A fixed instant, written in [offset] (tests).
  Clock.fixed(DateTime instant, {Duration offset = Duration.zero}) : this._(instant.toUtc(), offset);

  Clock._(this._fixed, this._offset);

  final DateTime? _fixed;
  final Duration? _offset;

  /// The current instant.
  DateTime now() => _fixed ?? DateTime.now();

  Duration get _off => _offset ?? DateTime.now().timeZoneOffset;
  DateTime get _local => now().toUtc().add(_off);

  /// Today as `YYYY-MM-DD` (F-19).
  String today() => _date(_local);

  /// Now as ISO 8601 with offset, seconds precision (F-18), e.g. `2026-11-10T12:00:00-05:00`.
  String isoNow() {
    final l = _local;
    final o = _off;
    final sign = o.isNegative ? '-' : '+';
    final h = o.inHours.abs().toString().padLeft(2, '0'), m = (o.inMinutes.abs() % 60).toString().padLeft(2, '0');
    return '${_date(l)}T${_pad(l.hour)}:${_pad(l.minute)}:${_pad(l.second)}$sign$h:$m';
  }

  static String _pad(int v) => v.toString().padLeft(2, '0');
  static String _date(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_pad(d.month)}-${_pad(d.day)}';
}

/// A semantic change (TDP §4.2.2): the only way the core changes a file.
sealed class Edit {
  const Edit();
}

/// Sets frontmatter [key] of [issue] to [value]. `status`, `priority`, `milestone`, `parent` and `type` keep the
/// header line in sync; leaving `In Progress` releases the claim.
final class SetProperty extends Edit {
  /// Creates the edit.
  const SetProperty(this.issue, this.key, this.value);

  /// Issue ID.
  final String issue;

  /// Frontmatter key.
  final String key;

  /// New value: null, text, number or a `List` of text. For `parent`, an issue ID or link.
  final Object? value;
}

/// Adds [item] to list [key] (`labels`, `blocked_by`, `waiting_on`, or a template list). For `blocked_by`, an issue ID
/// or link.
final class AddToList extends Edit {
  /// Creates the edit.
  const AddToList(this.issue, this.key, this.item);

  /// Issue ID.
  final String issue;

  /// List key.
  final String key;

  /// The item.
  final String item;
}

/// Removes [item] from list [key]. For `blocked_by`, an issue ID or link.
final class RemoveFromList extends Edit {
  /// Creates the edit.
  const RemoveFromList(this.issue, this.key, this.item);

  /// Issue ID.
  final String issue;

  /// List key.
  final String key;

  /// The item.
  final String item;
}

/// Checks or unchecks criterion [index] (0-based).
final class ToggleCriterion extends Edit {
  /// Creates the edit.
  const ToggleCriterion(this.issue, this.index, this.checked);

  /// Issue ID.
  final String issue;

  /// 0-based criterion index.
  final int index;

  /// The new state.
  final bool checked;
}

/// Appends a criterion (to `Exit criteria` for an epic).
final class AddCriterion extends Edit {
  /// Creates the edit.
  const AddCriterion(this.issue, this.text);

  /// Issue ID.
  final String issue;

  /// Criterion text.
  final String text;
}

/// Replaces the prose of section `## [section]` of [issue] with [text] (F-22): Why, Scope, Out of scope, Notes… The
/// rest of the file stays byte for byte. Criteria sections and the Log are refused (they have their own edits), as is
/// text holding a `#` or `##` heading (it would split the section).
final class SetSection extends Edit {
  /// Creates the edit.
  const SetSection(this.issue, this.section, this.text);

  /// Issue ID.
  final String issue;

  /// The section's name, e.g. `Why`.
  final String section;

  /// The new Markdown, with `\n` line endings; surrounding blank lines are dropped.
  final String text;
}

/// Appends a Log line authored by the actor (F-24).
final class AppendLog extends Edit {
  /// Creates the edit.
  const AppendLog(this.issue, this.text);

  /// Issue ID.
  final String issue;

  /// The text after the colon.
  final String text;
}

/// Claims [issue] for the actor (F-18). Refused if another live claim holds it.
final class ClaimIssue extends Edit {
  /// Creates the edit.
  const ClaimIssue(this.issue);

  /// Issue ID.
  final String issue;
}

/// Removes [issue]'s claim.
final class ReleaseIssue extends Edit {
  /// Creates the edit.
  const ReleaseIssue(this.issue);

  /// Issue ID.
  final String issue;
}

/// Changes [issue]'s title: the `title`, H1 and filename change together and every link to it is rewritten (FI-4).
final class SetTitle extends Edit {
  /// Creates the edit.
  const SetTitle(this.issue, this.title);

  /// Issue ID.
  final String issue;

  /// The new title.
  final String title;
}

/// Moves [issue] within its team (FI-4): to project [toProject]'s `Issues/` with [milestone] and [parent] (both
/// optional), or to Triage when [toProject] is null (no milestone, no parent, F-10). The ID never changes; links are
/// rewritten.
final class MoveIssue extends Edit {
  /// Creates the edit.
  const MoveIssue(this.issue, {this.toProject, this.milestone, this.parent});

  /// Issue ID.
  final String issue;

  /// Target project ID, or null for Triage.
  final String? toProject;

  /// Milestone in the target project.
  final String? milestone;

  /// Epic in the target project (ID or link).
  final String? parent;
}

/// Creates an issue in [team] (TAI-033, PRD UX-7): in [project]'s `Issues/` from its template, or in the team's
/// `Triage/` when [project] is null. [fields] fills frontmatter keys (`status`, `milestone`, `priority`, `labels`,
/// `blocked_by`, `parent`, `waiting_on`, `type`, `estimate`, template properties). The ID is the team's next free
/// number (F-12), claimed with an exclusive create when applied.
final class CreateIssue extends Edit {
  /// Creates the edit.
  const CreateIssue(this.team, this.title, {this.project, this.fields = const {}});

  /// Team key.
  final String team;

  /// Project ID, or null for Triage.
  final String? project;

  /// The title.
  final String title;

  /// Frontmatter values.
  final Map<String, Object?> fields;
}

/// Makes the issue the recurring template at [path] (F-38) is due to make for [day]: titled `<title> <day>`, with the
/// template's properties and body, in its project or its team's Triage; the template's `last_created` becomes [day]
/// in the same write. Refused when an issue for [day] (or later) was made already.
final class CreateRecurringIssue extends Edit {
  /// Creates the edit.
  const CreateRecurringIssue(this.path, this.day);

  /// The recurring template, workspace-relative.
  final String path;

  /// The day it is for, `YYYY-MM-DD`.
  final String day;
}

/// Sets [key] of the recurring template at [path] (F-38): `recurs` (a schedule that reads), `project` (a project of
/// the team, or null for its Triage) or `starts` (`YYYY-MM-DD`, or null).
final class SetRecurring extends Edit {
  /// Creates the edit.
  const SetRecurring(this.path, this.key, this.value);

  /// The recurring template, workspace-relative.
  final String path;

  /// `recurs`, `project` or `starts`.
  final String key;

  /// The new value.
  final String? value;
}

/// The workflow a new team starts with (F-5). Triage comes first: issues filed in a team's Triage start in it until
/// they are accepted into a project (F-10).
const defaultTeamStatuses = ['Triage', 'Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled'];

/// Creates a team (F-5): the folder `<name>/` with a `README.md`. [key] is 2–6 capital letters, unique in the
/// workspace. A team that names no [members] is led by the actor (a [Human]; an agent must name members).
final class CreateTeam extends Edit {
  /// Creates the edit.
  const CreateTeam(this.key, this.name, {this.members = const [], this.agents = const [], this.labels = const []});

  /// The issue key, e.g. `NEB`.
  final String key;

  /// The team's name; also its folder.
  final String name;

  /// Members; the first leads.
  final List<String> members;

  /// Agent names that work for this team.
  final List<String> agents;

  /// Labels issues can carry.
  final List<String> labels;
}

/// Creates a project in [team] (F-7, F-8): the next free `P-<KEY>-###` with a `README.md` (the project's overview,
/// scaffolded as a product requirements outline), a `Board.base` and a `Templates/Issue.md`.
final class CreateProject extends Edit {
  /// Creates the edit.
  const CreateProject(this.team, this.title, {this.status, this.targetDate});

  /// Team key.
  final String team;

  /// The project's title.
  final String title;

  /// One of the team's project statuses; its first when null.
  final String? status;

  /// `YYYY-MM-DD`, if any.
  final String? targetDate;
}

/// Creates the document [title] in [folder]: a library (the workspace's `_Library`, a team's or a project's) or a
/// folder inside one (F-6, F-37). With [body], the document starts with it under the title.
final class CreateDocument extends Edit {
  /// Creates the edit.
  const CreateDocument(this.folder, this.title, {this.body, this.template});

  /// A library or a folder in one, workspace-relative.
  final String folder;

  /// The title: the file name and the first heading.
  final String title;

  /// Text after the heading.
  final String? body;

  /// A document template of the folder's team ([documentTemplates]) to start from, instead of a blank page.
  final String? template;
}

/// Replaces everything after the frontmatter of the document, milestone, team README or project README at [path] with [body]
/// (what [noteBodyText] returns, edited). The frontmatter is untouched except `updated`, set to today when the note
/// has one (F-33). With [baseHash], the edit is
/// refused (`note-changed`) when the note is no longer the one the body was read from.
final class WriteBody extends Edit {
  /// Creates the edit.
  const WriteBody(this.path, this.body, {this.baseHash});

  /// The note's workspace-relative path.
  final String path;

  /// The new body, with `\n` line endings.
  final String body;

  /// The [Note.hash] the body was read from.
  final String? baseHash;
}

/// The text of [n] after its frontmatter, with `\n` line endings: what [WriteBody] replaces.
String noteBodyText(Note n) {
  final end = n.frontmatterEnd;
  final text = n.text.replaceAll('\r\n', '\n');
  if (end == null) return text;
  return text.split('\n').skip(end + 1).join('\n');
}

/// Sets `status`, `target_date` or `labels` of [project] (F-7), in its README. A `target_date` of null clears it.
/// Everything else about a project is set when it is created.
final class SetProjectProperty extends Edit {
  /// Creates the edit.
  const SetProjectProperty(this.project, this.key, this.value);

  /// Project ID.
  final String project;

  /// `status`, `target_date` or `labels`.
  final String key;

  /// One of the team's project statuses, a `YYYY-MM-DD` date (or null), or a list of the team's project labels.
  final Object? value;
}

/// Sets `status` or `target_date` of milestone [milestone] of [project] (F-27). A `target_date` of null clears it.
final class SetMilestoneProperty extends Edit {
  /// Creates the edit.
  const SetMilestoneProperty(this.project, this.milestone, this.key, this.value);

  /// Project ID.
  final String project;

  /// Milestone ID, e.g. `M2`.
  final String milestone;

  /// `status` or `target_date`.
  final String key;

  /// One of the team's milestone statuses, a `YYYY-MM-DD` date, or null for `target_date`.
  final Object? value;
}

/// Creates the next milestone of [project] (F-27, F-28): `M<n> <name>.md` in its `Milestones/`, with the standard
/// sections and the issues embed.
final class CreateMilestone extends Edit {
  /// Creates the edit.
  const CreateMilestone(this.project, this.name, {this.status, this.targetDate});

  /// Project ID.
  final String project;

  /// The name after `M<n>`.
  final String name;

  /// One of the team's milestone statuses; the first of them when null.
  final String? status;

  /// `YYYY-MM-DD`, if any.
  final String? targetDate;
}

/// Renames milestone [milestone] of [project] to `M<n> <name>`: its title, heading and file name, and every link to
/// it (including the milestone link in the header line of each of its issues).
final class RenameMilestone extends Edit {
  /// Creates the edit.
  const RenameMilestone(this.project, this.milestone, this.name);

  /// Project ID.
  final String project;

  /// Milestone ID.
  final String milestone;

  /// The new name after `M<n>`.
  final String name;
}

/// Statuses TickifyAI's rules give a meaning to (Triage issues start in Triage, project issues in Backlog, Todo is
/// ready, leaving In Progress releases a claim, In Review checks criteria, Canceled and Done resolve): a team can
/// reorder them, not rename or remove them.
const builtinStatuses = defaultTeamStatuses;

/// Sets one of a team's lists (F-5): `statuses`, `labels`, `project_statuses`, `project_labels`,
/// `milestone_statuses`, `document_statuses` or `document_final_statuses`, to [values], in that order. [renames] maps
/// an old value to its new name: every issue, project, milestone or document of the team that has it is changed too.
/// A status that is dropped must be unused; a label that is dropped is removed from what has it. Built-in issue
/// statuses ([builtinStatuses]) stay. `document_final_statuses` are some of `document_statuses` (none is fine), never
/// the first: that is where a new document starts (F-39).
final class SetTeamList extends Edit {
  /// Creates the edit.
  const SetTeamList(this.team, this.key, this.values, {this.renames = const {}});

  /// Team key.
  final String team;

  /// `statuses`, `labels`, `project_statuses`, `project_labels`, `milestone_statuses`, `document_statuses` or
  /// `document_final_statuses`.
  final String key;

  /// The new list.
  final List<String> values;

  /// Old value → new value.
  final Map<String, String> renames;
}

/// Makes the opened folder a TickifyAI workspace (F-1): `type: workspace` and `format` in its `README.md`, which is
/// created when there is none. Nothing else changes. Refused for a folder that is a workspace already, one with a
/// newer format, or whose README is another kind of note.
final class InitWorkspace extends Edit {
  /// Creates the edit.
  const InitWorkspace(this.title);

  /// The workspace's title.
  final String title;
}

/// The overview a new project's README starts with when its team has no `Templates/Project.md`: its title, then a
/// product brief to fill in (each `[…]` says what goes there). `{{id}}`, `{{title}}`, `{{team}}` and `{{date}}` are
/// filled in. The title line stays first: a template's first heading becomes the note's title (F-9).
const defaultProjectTemplate = '''# {{id}} {{title}}

# 👀 Background

[Explain the purpose of this project and/or what problem it's solving.]

# 🏆 Goals

[High-level goals of this project.]

# 📊 Success Metrics

[Trackable metrics to tell if this project was successful.]

# 📋 Requirements

[Explain the what this project needs and why it needs it.]

# 🎨 UI/UX Design

[High-level Mermaid flow diagrams and/or fidelity UI mockups.]

# 📜 Related Documents

[Link any related documentations]

# ⚖️ Open Decisions

[Checklist of any open questions / decisions made.]
''';

/// What a new document template starts as.
const defaultDocumentTemplate = '''# {{title}}

What this document is for, in a sentence.

## Context

## Details
''';

/// Where [team]'s project overview template lives (F-9: a template, never a note).
String projectTemplatePath(Team team) => '${team.folder}/Templates/Project.md';

/// [teamKey]'s document templates (`<Team>/Templates/Documents/*.md`), by name.
List<Note> documentTemplates(Workspace ws, String teamKey) {
  final team = ws.team(teamKey);
  if (team == null) return const [];
  final folder = '${team.folder}/Templates/Documents/';
  return [
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.template && n.path.startsWith(folder) && !n.path.substring(folder.length).contains('/')) n,
  ]..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
}

/// A template's text with `{{key}}` replaced by [values] (unknown keys stay as they are).
String fillTemplate(String text, Map<String, String> values) =>
    text.replaceAllMapped(RegExp(r'\{\{\s*(\w+)\s*\}\}'), (m) => values[m[1]] ?? m[0]!);

/// [body] with [heading] as its H1: the first line when it is a heading, else on top.
String withHeading(String body, String heading) {
  final lines = body.replaceAll('\r\n', '\n').replaceFirst(RegExp(r'^\n+'), '').split('\n');
  final out = lines.isNotEmpty && lines.first.startsWith('# ')
      ? ['# $heading', ...lines.skip(1)]
      : ['# $heading', '', ...lines];
  final text = out.join('\n');
  return text.endsWith('\n') ? text : '$text\n';
}

/// Creates a template of [team]: a `document` template named [name] in `Templates/Documents/`, the team's `project`
/// overview template (`Templates/Project.md`, which starts as [defaultProjectTemplate]), or its `issue` template
/// (`Templates/Issue.md`, which starts as the built-in issue template).
final class CreateTemplate extends Edit {
  /// Creates the edit.
  const CreateTemplate(this.team, this.kind, {this.name});

  /// Team key.
  final String team;

  /// `document`, `project`, `issue` or `recurring` (F-38).
  final String kind;

  /// The document template's name.
  final String? name;
}

/// Deletes the team template at [path] (a document template, or the project template: projects then use the
/// built-in). A project's `Templates/Issue.md` is its schema, not a template of this kind.
final class DeleteTemplate extends Edit {
  /// Creates the edit.
  const DeleteTemplate(this.path);

  /// Workspace-relative path.
  final String path;
}

/// Renames the document template at [path] to [name].
final class RenameTemplate extends Edit {
  /// Creates the edit.
  const RenameTemplate(this.path, this.name);

  /// Workspace-relative path.
  final String path;

  /// The new name.
  final String name;
}

/// Makes the folder [name] in [parent]: the Library (`_Library`) or a folder in it (F-37).
final class CreateFolder extends Edit {
  /// Creates the edit.
  const CreateFolder(this.parent, this.name);

  /// The folder it goes in, workspace-relative.
  final String parent;

  /// The new folder's name.
  final String name;
}

/// Renames the document at [path] to [name]: its file, and its `# Title` when that is its old name. Links to it are
/// rewritten (F-31).
final class RenameDocument extends Edit {
  /// Creates the edit.
  const RenameDocument(this.path, this.name);

  /// Workspace-relative path.
  final String path;

  /// The new name.
  final String name;
}

/// Moves the document at [path] to `.trash/` (F-37), where undo, or Obsidian, can put it back.
final class DeleteDocument extends Edit {
  /// Creates the edit.
  const DeleteDocument(this.path);

  /// Workspace-relative path.
  final String path;
}

/// Sets the status of the team document at [path] to [status], one of its team's `document_statuses` (F-39). Only a
/// human sets a final status. A document without frontmatter gets some; `updated` is set when it has one (F-6). The
/// Library's documents have no status.
final class SetDocumentStatus extends Edit {
  /// Creates the edit.
  const SetDocumentStatus(this.path, this.status);

  /// The document's workspace-relative path.
  final String path;

  /// One of its team's document statuses.
  final String status;
}

/// Makes a new version of the final team document at [path] (F-40): a minor revision (`1.3` → `1.4`) or a [major]
/// one (`2.0`). The newest version keeps the plain file name: the document is renamed `<name> <version>` (links to it
/// follow it, so they still cite what they cited) and a copy takes its place, in the first status, with the next
/// `version` and `supersedes` linking back. Only the latest version, once final, gets a new one.
final class NewDocumentVersion extends Edit {
  /// Creates the edit.
  const NewDocumentVersion(this.path, {this.major = false});

  /// The document's workspace-relative path.
  final String path;

  /// A major revision, not a minor one.
  final bool major;
}

/// Renames the Library folder at [path] to [name]. Links into it by path are rewritten (F-31).
final class RenameFolder extends Edit {
  /// Creates the edit.
  const RenameFolder(this.path, this.name);

  /// Workspace-relative path.
  final String path;

  /// The new name.
  final String name;
}

/// Moves the Library document or folder at [path] into [folder]: the Library (`_Library`) or a folder in it (F-37).
/// Links to it by path follow (F-31).
final class MoveToFolder extends Edit {
  /// Creates the edit.
  const MoveToFolder(this.path, this.folder);

  /// The document or folder, workspace-relative.
  final String path;

  /// Where it goes.
  final String folder;
}

/// Moves everything in a team's or project's `Resources/` (where their documents were kept before they had a
/// Library) into its Library, `<Team>/_Library` or `<project>/_Library` (F-37), folders and all. Links to them follow
/// (F-31). When the Library has something of the same name, nothing moves (`exists`).
final class MoveResourcesToLibrary extends Edit {
  /// Creates the edit for [owner]: a team's key (`ORB`) or a project's ID (`P-ORB-001`).
  const MoveResourcesToLibrary(this.owner);

  /// A team's key or a project's ID.
  final String owner;
}

/// Brings [project]'s `Board.base` up to date (F-32): a view for each milestone that has none, and its own filter
/// pointed at the project's `Issues/` folder again when it names a folder outside the project (after the project
/// folder was renamed by hand). The fix for `board-view-missing` and `board-folder-stale`.
final class RepairBoard extends Edit {
  /// Creates the edit.
  const RepairBoard(this.project);

  /// Project ID.
  final String project;
}

/// Moves the library folder at [path], with everything in it, to `.trash/` (F-37).
final class DeleteFolder extends Edit {
  /// Creates the edit.
  const DeleteFolder(this.path);

  /// Workspace-relative path.
  final String path;
}

/// Stamps `updated` and re-syncs the header line of [issue] (the fix for `updated-stale` and header line problems).
final class Touch extends Edit {
  /// Creates the edit.
  const Touch(this.issue);

  /// Issue ID.
  final String issue;
}

/// Rewrites [issue]'s frontmatter [key] in TickifyAI's form (the fix for `yaml-unquoted-link`).
final class RequoteField extends Edit {
  /// Creates the edit.
  const RequoteField(this.issue, this.key);

  /// Issue ID.
  final String issue;

  /// Frontmatter key.
  final String key;
}

/// In the note at [path] (any kind), changes links whose target is [from] to target [to] (the fix for `link-case`
/// and repairable `link-unresolved`). Doesn't stamp `updated`.
final class RewriteLink extends Edit {
  /// Creates the edit.
  const RewriteLink(this.path, this.from, this.to);

  /// The note.
  final String path;

  /// The target as written.
  final String from;

  /// The new target.
  final String to;
}

/// Several edits as one step (bulk edit, one undo).
final class Batch extends Edit {
  /// Creates the edit.
  const Batch(this.edits);

  /// The edits, applied in order.
  final List<Edit> edits;
}

/// [edits] as one edit to apply: none, the one, or a [Batch] (one undo step, PRD UX-9).
Edit? asOneEdit(List<Edit> edits) => switch (edits.length) {
  0 => null,
  1 => edits.single,
  _ => Batch(edits),
};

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

/// Puts files back exactly as they were: the inverse of every plan. Each entry is guarded by the hash the file must
/// still have, so a later change is never overwritten.
final class RestoreFiles extends Edit {
  /// Creates the edit.
  const RestoreFiles(this.changes);

  /// The file changes that restore the previous state.
  final List<FileChange> changes;
}

/// One file change in a [Plan].
sealed class FileChange {
  const FileChange();

  /// The path the change writes (its destination, for a move).
  String get path;
}

/// Replaces [path]'s text, if its hash is still [baseHash].
final class Patch extends FileChange {
  /// Creates the change.
  const Patch(this.path, this.baseHash, this.text);

  @override
  final String path;

  /// The hash the file must have.
  final String baseHash;

  /// The new text.
  final String text;
}

/// Creates [path], which must not exist. With [unique], no file in [within] may start with it (an issue ID).
final class Create extends FileChange {
  /// Creates the change.
  const Create(this.path, this.text, {this.unique, this.within = const []});

  @override
  final String path;

  /// The text.
  final String text;

  /// A filename prefix that must be free in [within], e.g. `ORB-021 `.
  final String? unique;

  /// Folders searched for [unique]: the team's `Triage/` and every project's `Issues/`.
  final List<String> within;
}

/// Deletes [path], if its hash is still [baseHash] (the inverse of [Create]).
final class Delete extends FileChange {
  /// Creates the change.
  const Delete(this.path, this.baseHash);

  @override
  final String path;

  /// The hash the file must have.
  final String baseHash;
}

/// Moves [from] to [path].
final class Move extends FileChange {
  /// Creates the change.
  const Move(this.from, this.path);

  /// The current path.
  final String from;

  @override
  final String path;
}

/// Makes the folder [path] and its parents; nothing may be there yet.
final class MakeFolder extends FileChange {
  /// Creates the change.
  const MakeFolder(this.path);

  @override
  final String path;
}

/// Removes the folder [path], if it is empty (the inverse of [MakeFolder]).
final class RemoveFolder extends FileChange {
  /// Creates the change.
  const RemoveFolder(this.path);

  @override
  final String path;
}

/// Moves the folder [from], with everything in it, to [path].
final class MoveFolder extends FileChange {
  /// Creates the change.
  const MoveFolder(this.from, this.path);

  /// The current path.
  final String from;

  @override
  final String path;
}

/// What an edit becomes against the current files: the changes, and the edit that undoes them exactly.
final class Plan {
  /// Creates a plan.
  const Plan(this.changes, this.inverse);

  /// The file changes, in order.
  final List<FileChange> changes;

  /// Restores every touched file to its previous bytes.
  final RestoreFiles inverse;
}

/// The result of [plan].
sealed class PlanResult {
  const PlanResult();
}

/// The edit is allowed; here is its plan.
final class Planned extends PlanResult {
  /// Creates the result.
  const Planned(this.plan);

  /// The plan.
  final Plan plan;
}

/// The edit is refused; [problem] says why (a rule, a missing issue, unsupported YAML, contention…).
final class Rejected extends PlanResult implements ApplyResult {
  /// Creates the result.
  const Rejected(this.problem);

  /// Why.
  final Problem problem;
}

const _priorityNames = ['None', 'Urgent', 'High', 'Medium', 'Low'];
const _standardOrder = [
  'id', 'title', 'type', 'status', 'milestone', 'priority', 'labels', 'blocked_by', 'parent', 'waiting_on', //
  'claimed_by', 'claimed_at', 'estimate', 'aliases', 'created', 'updated',
];

/// Plans [edit] as [actor] against [ws] (TDP TD-4): pure; nothing is written. Every issue it touches gets
/// `updated` = today (F-34) and a header line that agrees with its frontmatter (F-21).
PlanResult plan(Workspace ws, Edit edit, Actor actor, Clock clock) {
  final p = _Planner(ws, actor, clock);
  final problem = p.run(edit);
  if (problem != null) return Rejected(problem);
  return Planned(p.finish());
}

class _Planner {
  _Planner(this.ws, this.actor, this.clock);

  final Workspace ws;
  final Actor actor;
  final Clock clock;

  /// Current texts of touched files, and their original texts.
  final _texts = <String, String>{};
  final _originals = <String, String>{};

  Problem? run(Edit edit) {
    switch (edit) {
      case Batch(:final edits):
        for (final e in edits) {
          final p = run(e);
          if (p != null) return p;
        }
        return null;
      case RestoreFiles():
        return _problem('not-plannable', 'RestoreFiles is applied directly, not planned', '');
      case SetProperty(:final issue, :final key, :final value):
        return _onIssue(issue, (i, n) => _setProperty(i, n, key, value));
      case AddToList(:final issue, :final key, :final item):
        return _onIssue(issue, (i, n) => _listOp(i, n, key, item, add: true));
      case RemoveFromList(:final issue, :final key, :final item):
        return _onIssue(issue, (i, n) => _listOp(i, n, key, item, add: false));
      case ToggleCriterion(:final issue, :final index, :final checked):
        return _onIssue(issue, (i, n) => toggleCriterion(n, index, checked));
      case AddCriterion(:final issue, :final text):
        return _onIssue(
          issue,
          (i, n) => addCriterion(n, text, section: i.type == IssueType.epic ? 'Exit criteria' : 'Acceptance criteria'),
        );
      case SetSection(:final issue, :final section, :final text):
        return _onIssue(issue, (i, n) => setSectionText(n, section, text));
      case AppendLog(:final issue, :final text):
        return _onIssue(issue, (i, n) => appendLog(n, '- ${clock.today()}${_author(i)}: $text'));
      case ClaimIssue(:final issue):
        return _onIssue(issue, (i, n) => _claim(i, n));
      case ReleaseIssue(:final issue):
        return _onIssue(issue, (i, n) => _release(n));
      case SetTitle(:final issue, :final title):
        return _setTitle(issue, title);
      case MoveIssue(:final issue, :final toProject, :final milestone, :final parent):
        return _move(issue, toProject, milestone, parent);
      case CreateIssue(:final team, :final project, :final title, :final fields):
        return _create(team, project, title, fields);
      case CreateRecurringIssue():
        return _createRecurring(edit);
      case SetRecurring():
        return _setRecurring(edit);
      case CreateTemplate():
        return _createTemplate(edit);
      case DeleteTemplate():
        return _deleteTemplate(edit);
      case RenameTemplate():
        return _renameTemplate(edit);
      case CreateFolder():
        return _createFolder(edit);
      case RenameDocument():
        return _renameDocument(edit);
      case DeleteDocument():
        return _deleteDocument(edit);
      case SetDocumentStatus():
        return _setDocumentStatus(edit);
      case NewDocumentVersion():
        return _newDocumentVersion(edit);
      case RenameFolder():
        return _renameFolder(edit);
      case DeleteFolder():
        return _deleteFolder(edit);
      case MoveResourcesToLibrary():
        return _moveResourcesToLibrary(edit);
      case RepairBoard():
        return _repairBoard(edit);
      case MoveToFolder():
        return _moveToFolder(edit);
      case SetTeamList():
        return _setTeamList(edit);
      case InitWorkspace():
        return _initWorkspace(edit);
      case SetProjectProperty():
        return _setProjectProperty(edit);
      case SetMilestoneProperty():
        return _setMilestoneProperty(edit);
      case CreateMilestone():
        return _createMilestone(edit);
      case RenameMilestone():
        return _renameMilestone(edit);
      case CreateTeam():
        return _createTeam(edit);
      case CreateProject():
        return _createProject(edit);
      case CreateDocument():
        return _createDocument(edit);
      case WriteBody():
        return _writeBody(edit);
      case Touch(:final issue):
        return _onIssue(issue, (i, n) => TextOk(n.text), force: true);
      case RequoteField(:final issue, :final key):
        return _onIssue(issue, (i, n) => rewriteField(n, key, n[key]));
      case RewriteLink(:final path, :final from, :final to):
        final n = ws.notes[path];
        if (n == null) return _problem('not-found', 'no note $path', path);
        final current = _texts[path] ?? n.text;
        _originals.putIfAbsent(path, () => n.text);
        _texts[path] = rewriteLinks(current, (l) => l.target == from ? to : null);
        return null;
    }
  }

  /// Original path → new path, for renamed or moved issues.
  final _moves = <String, String>{};

  /// New files: path → text.
  final _creates = <String, String>{};

  /// New files that aren't issues (teams, projects, documents), in creation order.
  final _extra = <Create>[];

  /// New issue ID → the folders its ID must be free in.
  final _issueFolders = <String, List<String>>{};

  /// Issue ID → project it is moving to (null for Triage), for header sync.
  final _targetProject = <String, String?>{};

  Plan finish() {
    final changes = <FileChange>[];
    final inverse = <FileChange>[];
    for (final path in _texts.keys) {
      final before = _originals[path]!, after = _texts[path]!;
      if (before == after) continue;
      changes.add(Patch(path, hashText(before), after));
      inverse.add(Patch(path, hashText(after), before));
    }
    for (final e in _creates.entries) {
      final id = e.key.split('/').last.split(' ').first;
      changes.add(Create(e.key, e.value, unique: '$id ', within: _issueFolders[id]!));
      inverse.add(Delete(e.key, hashText(e.value)));
    }
    for (final c in _extra) {
      changes.add(c);
      inverse.add(Delete(c.path, hashText(c.text)));
    }
    _deletes.forEach((path, text) {
      changes.add(Delete(path, hashText(text)));
      inverse.add(Create(path, text));
    });
    // Patches first, at the original paths; then moves; then files made where a move left room. The inverse removes
    // those first, moves back, then restores the texts.
    _moves.forEach((from, to) {
      if (from != to) changes.add(Move(from, to));
    });
    for (final c in _afterMoves) {
      changes.add(c);
    }
    final back = [
      for (final e in _moves.entries)
        if (e.key != e.value) Move(e.value, e.key),
    ];
    // New folders before anything goes in them; folder moves last, after the files in them are patched where they
    // are. The inverse moves folders back first and removes new folders last.
    return Plan(
      [for (final f in _makeFolders) MakeFolder(f), ...changes, for (final (a, b) in _folderMoves) MoveFolder(a, b)],
      RestoreFiles([
        for (final (a, b) in _folderMoves.reversed) MoveFolder(b, a),
        for (final c in _afterMoves.reversed) Delete(c.path, hashText(c.text)),
        ...back.reversed,
        ...inverse,
        for (final f in _makeFolders.reversed) RemoveFolder(f),
      ]),
    );
  }

  /// Folders this plan makes, in order.
  final _makeFolders = <String>[];

  /// Files this plan creates after its moves, at paths a move frees (a document's new version, F-40).
  final _afterMoves = <Create>[];

  /// Folders this plan moves (from, to), in order.
  final _folderMoves = <(String, String)>[];

  Problem _problem(String code, String message, String path) => Problem(code, message, path: path);

  /// Runs [op] on the issue's current text (with earlier steps of this plan applied), then stamps `updated` and
  /// syncs the header line.
  Problem? _onIssue(String id, TextResult Function(Issue i, Note n) op, {bool force = false}) {
    final i = ws.issue(id);
    if (i == null) return _problem('not-found', 'no issue $id', '');
    _originals.putIfAbsent(i.path, () => i.note.text);
    final note = parseNote(i.path, _texts[i.path] ?? i.note.text);
    final r = op(i, note);
    if (r is TextRefused) return r.problem;
    var text = (r as TextOk).text;
    if (text == note.text && !force) {
      _texts[i.path] = text;
      return null;
    }
    final stamped = setField(parseNote(i.path, text), 'updated', clock.today(), order: _order(i));
    if (stamped is TextRefused) return stamped.problem;
    text = (stamped as TextOk).text;
    final synced = _syncHeader(i, parseNote(i.path, text));
    if (synced is TextRefused) return synced.problem;
    _texts[i.path] = (synced as TextOk).text;
    return null;
  }

  List<String> _order(Issue i) {
    final template = i.projectId == null ? null : ws.project(i.projectId!)?.template;
    if (template == null) return _standardOrder;
    final order = <String>[..._standardOrder];
    for (final s in template.properties) {
      if (!order.contains(s.key)) order.insert(order.indexOf('estimate'), s.key);
    }
    return order;
  }

  TextResult _syncHeader(Issue i, Note n) {
    final priority = n.integer('priority');
    final name = priority != null && priority >= 0 && priority < 5 ? _priorityNames[priority] : '${n['priority']}';
    String? milestoneLink;
    final projectId = _targetProject.containsKey(i.id) ? _targetProject[i.id] : i.projectId;
    final project = projectId == null ? null : ws.project(projectId);
    if (project != null) {
      final m = project.milestones[n.string('milestone')];
      milestoneLink = m == null ? n.headerLine?.milestone : pathLink(m.note.path, m.title);
    }
    String? parentLink;
    final parent = n.string('parent');
    if (parent != null) {
      final p = ws.index.resolveIssue(parent, i.teamKey);
      parentLink = p == null ? parent : issueLink(p.id, p.title);
    }
    final header = formatHeaderLine(
      milestoneLink: milestoneLink,
      priorityName: name,
      parentLink: parentLink,
      epic: n.string('type') == 'epic',
    );
    if (n.headerLine?.raw == header) return TextOk(n.text);
    return setHeaderLine(n, header);
  }

  Problem? _setTitle(String id, String title) {
    final i = ws.issue(id);
    if (i == null) return _problem('not-found', 'no issue $id', '');
    final t = title.trim();
    if (t.isEmpty) return _problem('title-empty', 'a title cannot be empty', i.path);
    final p = _onIssue(id, (i, n) {
      final r = setField(n, 'title', t, order: _order(i));
      return r is TextOk ? setH1(parseNote(i.path, r.text), '${i.id} $t') : r;
    });
    if (p != null) return p;
    final folder = i.path.substring(0, i.path.lastIndexOf('/'));
    return _relocate(i, '$folder/${i.id} ${sanitizeTitle(t)}.md');
  }

  Problem? _move(String id, String? toProject, String? milestone, String? parent) {
    final i = ws.issue(id);
    if (i == null) return _problem('not-found', 'no issue $id', '');
    final team = ws.team(i.teamKey)!;
    final project = toProject == null ? null : ws.project(toProject);
    if (toProject != null && project == null) return _problem('not-found', 'no project $toProject', i.path);
    if (project != null && project.teamKey != i.teamKey) {
      return _problem('cross-team-move', 'moving to another team is not in the MVP (TDP §5)', i.path);
    }
    if (milestone != null && (project == null || !project.milestones.containsKey(milestone))) {
      return _problem('milestone-unknown', '$milestone is not a milestone of ${toProject ?? 'Triage'}', i.path);
    }
    String? parentLink;
    if (parent != null) {
      final e = ws.index.resolveIssue(parent, i.teamKey);
      if (project == null || e == null || e.projectId != project.id) {
        return _problem('not-found', 'no epic $parent in ${toProject ?? 'Triage'}', i.path);
      }
      if (e.type != IssueType.epic) return _problem('parent-not-epic', '${e.id} is not an epic', i.path);
      parentLink = issueLink(e.id, e.title);
    }
    _targetProject[i.id] = project?.id;
    final p = _onIssue(id, (i, n) {
      final order = project == null ? _standardOrder : _order(i);
      TextResult r;
      if (project == null) {
        r = removeField(n, 'milestone');
        if (r is TextOk) r = removeField(parseNote(i.path, r.text), 'parent');
      } else {
        r = milestone == null ? removeField(n, 'milestone') : setField(n, 'milestone', milestone, order: order);
        if (r is TextOk) r = setField(parseNote(i.path, r.text), 'parent', parentLink, order: order);
        // Accepted into a project: out of the Triage status, into the workflow.
        if (r is TextOk && i.status == 'Triage' && team.statuses.contains('Backlog')) {
          r = setField(parseNote(i.path, r.text), 'status', 'Backlog', order: order);
        }
      }
      return r;
    });
    if (p != null) return p;
    final name = i.path.split('/').last;
    final to = project == null ? '${team.folder}/Triage/$name' : '${project.folder}/Issues/$name';
    return _relocate(i, to);
  }

  Problem? _createRecurring(CreateRecurringIssue e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final r = recurringIssues(ws).where((x) => x.path == e.path).firstOrNull;
    if (r == null) return _problem('not-found', 'no recurring template ${e.path}', e.path);
    if (r.cadence == null) return _problem('recurs-invalid', '"${r.recurs}" is not a schedule (F-38)', e.path);
    final day = DateTime.tryParse(e.day);
    if (day == null || !_isoDate.hasMatch(e.day)) return _problem('date-invalid', 'a day is YYYY-MM-DD', e.path);
    if (r.lastCreated != null && !day.isAfter(r.lastCreated!)) {
      return _problem('already-created', '${r.name} already made its issue for ${isoDay(r.lastCreated!)}', e.path);
    }
    final lines = r.note.text.replaceAll('\r\n', '\n').split('\n');
    final body = r.note.frontmatterEnd == null ? r.note.text : lines.skip(r.note.frontmatterEnd! + 1).join('\n');
    final made = _create(r.teamKey, r.project, '${r.title} ${e.day}', r.fields, body: body);
    if (made != null) return made;
    return _setNoteField(e.path, 'last_created', e.day, const []);
  }

  static const _recurringOrder = ['recurs', 'project', 'title', 'starts'];

  Problem? _setRecurring(SetRecurring e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final r = recurringIssues(ws).where((x) => x.path == e.path).firstOrNull;
    if (r == null) return _problem('not-found', 'no recurring template ${e.path}', e.path);
    final v = e.value?.trim();
    switch (e.key) {
      case 'recurs':
        if (v == null || parseCadence(v) == null) {
          return _problem(
            'recurs-invalid',
            '"${v ?? ''}" is not a schedule (daily, weekly on Mon, monthly on the 1st…)',
            e.path,
          );
        }
      case 'project':
        final p = v == null || v.isEmpty ? null : ws.project(v);
        if (v != null && v.isNotEmpty && (p == null || p.teamKey != r.teamKey)) {
          return _problem('not-found', '$v is not a project of ${r.teamKey}', e.path);
        }
      case 'starts':
        if (v != null && v.isNotEmpty && !_isoDate.hasMatch(v)) {
          return _problem('date-invalid', 'a day is YYYY-MM-DD', e.path);
        }
      default:
        return _problem('not-settable', '${e.key} of a recurring template is not changed by this edit', e.path);
    }
    if (v == null || v.isEmpty) {
      final n = ws.notes[e.path]!;
      final text = _texts[e.path] ?? n.text;
      final removed = removeField(parseNote(e.path, text), e.key);
      if (removed is TextRefused) return removed.problem;
      _originals.putIfAbsent(e.path, () => n.text);
      _texts[e.path] = (removed as TextOk).text;
      return null;
    }
    return _setNoteField(e.path, e.key, v, _recurringOrder);
  }

  Problem? _create(String teamKey, String? projectId, String title, Map<String, Object?> fields, {String? body}) {
    final team = ws.team(teamKey);
    if (team == null) return _problem('not-found', 'no team $teamKey', '');
    final project = projectId == null ? null : ws.project(projectId);
    if (projectId != null && (project == null || project.teamKey != teamKey)) {
      return _problem('not-found', 'no project $projectId in $teamKey', '');
    }
    final t = title.trim();
    if (t.isEmpty) return _problem('title-empty', 'a title cannot be empty', '');
    final id = nextIssueId(ws, teamKey, taken: _creates.keys.map((p) => p.split('/').last.split(' ').first));
    final folder = project == null ? '${team.folder}/Triage' : '${project.folder}/Issues';
    final path = '$folder/$id ${sanitizeTitle(t)}.md';
    final order = project == null ? _standardOrder : _orderFor(project);
    // A project's issues start from its template; Triage issues from the team's, else the built-in one.
    final template = project?.template ?? (project == null ? team.issueTemplate : null);
    var text = template == null ? _triageTemplate(teamKey) : _fromTemplate(template);
    if (body != null) {
      // A recurring template's own body (F-38), criteria and all, under the frontmatter; its H1 becomes the issue's.
      final lines = text.split('\n');
      final end = parseNote(path, text).frontmatterEnd;
      final head = end == null ? '' : '${lines.take(end + 1).join('\n')}\n';
      var b = body.trimLeft();
      if (!b.startsWith('# ')) b = '# $id\n\n$b';
      text = '$head\n$b';
      if (!text.endsWith('\n')) text = '$text\n';
    }
    String? fail;
    void set(String key, Object? value) {
      if (fail != null) return;
      final r = setField(parseNote(path, text), key, value, order: order);
      if (r is TextRefused) {
        fail = r.problem.message;
      } else {
        text = (r as TextOk).text;
      }
    }

    set('id', id);
    set('title', t);
    // A Triage issue starts in the Triage status (when the team has one) with no priority: it has not been looked at
    // yet. A project issue starts in Backlog, at the template's priority.
    final triageStatus = project == null && team.statuses.contains('Triage');
    final values = <String, Object?>{
      'status': triageStatus ? 'Triage' : 'Backlog',
      'priority': project == null ? 0 : 3,
      'type': 'issue',
      ...fields,
    };
    for (final e in values.entries) {
      var v = e.value;
      switch (e.key) {
        case 'id' || 'title' || 'created' || 'updated':
          continue;
        case 'status':
          if (!team.statuses.contains(v)) {
            return _problem('status-unknown', '"$v" is not one of $teamKey\'s statuses', path);
          }
        case 'milestone':
          if (v != null && (project == null || !project.milestones.containsKey(v))) {
            return _problem('milestone-unknown', '$v is not a milestone of ${projectId ?? 'Triage'}', path);
          }
        case 'parent':
          if (v != null) {
            final p = ws.index.resolveIssue('$v', teamKey);
            if (p == null || p.projectId != projectId) {
              return _problem('not-found', 'no epic $v in ${projectId ?? 'Triage'}', path);
            }
            if (p.type != IssueType.epic) return _problem('parent-not-epic', '${p.id} is not an epic', path);
            v = issueLink(p.id, p.title);
          }
        case 'labels':
          for (final l in (v as List? ?? const []).cast<String>()) {
            if (!team.labels.contains(l)) {
              return _problem('label-unknown', '"$l" is not one of $teamKey\'s labels', path);
            }
          }
        case 'blocked_by':
          final links = <String>[];
          for (final raw in (v as List? ?? const []).cast<String>()) {
            final b = ws.index.resolveIssue(raw, teamKey);
            if (b == null) return _problem('not-found', 'no issue $raw in $teamKey', path);
            links.add(issueLink(b.id, b.title));
          }
          v = links;
        case 'priority':
          if (v is! int || v < 0 || v > 4) return _problem('priority-invalid', 'priority must be 0–4', path);
      }
      set(e.key, v);
    }
    if (project == null) {
      for (final k in ['milestone', 'parent']) {
        final r = removeField(parseNote(path, text), k);
        text = (r as TextOk).text;
      }
    } else if (!values.containsKey('milestone')) {
      // The template's default milestone stays only if the project has it.
      final m = parseNote(path, text).string('milestone');
      if (m != null && !project.milestones.containsKey(m)) {
        text = (removeField(parseNote(path, text), 'milestone') as TextOk).text;
      }
    }
    set('created', clock.today());
    set('updated', clock.today());
    if (fail != null) return _problem('unsupported-yaml', fail!, path);
    final h1 = setH1(parseNote(path, text), '$id $t');
    if (h1 is TextRefused) return h1.problem;
    text = (h1 as TextOk).text;
    // The template's placeholder Log line becomes the creation line, attributed like any Log line.
    final created = '- ${clock.today()}${_authorFor(team)}: created.';
    text = text.contains('- YYYY-MM-DD: created.')
        ? text.replaceFirst('- YYYY-MM-DD: created.', created)
        : (appendLog(parseNote(path, text), created) as TextOk).text;
    final header = _headerFor(parseNote(path, text), project, teamKey);
    final synced = header == null ? TextOk(text) : setHeaderLine(parseNote(path, text), header);
    if (synced is TextRefused) return synced.problem;
    _creates[path] = (synced as TextOk).text;
    _issueFolders[id] = [
      '${team.folder}/Triage',
      for (final p in ws.projects.values.where((p) => p.teamKey == teamKey)) '${p.folder}/Issues',
    ];
    return null;
  }

  /// Sets [key] of the note at [path] and stamps `updated`.
  Problem? _setNoteField(String path, String key, Object? value, List<String> order) {
    final n = ws.notes[path];
    if (n == null) return _problem('not-found', 'no note $path', path);
    var text = _texts[path] ?? n.text;
    for (final (k, v) in [(key, value), ('updated', clock.today())]) {
      final r = setField(parseNote(path, text), k, v, order: order);
      if (r is TextRefused) return r.problem;
      text = (r as TextOk).text;
    }
    _originals.putIfAbsent(path, () => n.text);
    _texts[path] = text;
    return null;
  }

  static final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Checks a `status` / `target_date` value for [path]'s kind; null when fine.
  Problem? _checkNoteValue(String path, String key, Object? value, List<String> statuses, String what) {
    switch (key) {
      case 'status':
        if (value is! String || !statuses.contains(value)) {
          return _problem('status-unknown', '"$value" is not a $what status (${statuses.join(', ')})', path);
        }
      case 'target_date':
        if (value != null && (value is! String || !_isoDate.hasMatch(value))) {
          return _problem('date-invalid', 'a target date is YYYY-MM-DD, not "$value"', path);
        }
      default:
        return _problem('not-settable', '$key of a $what is not changed by this edit', path);
    }
    return null;
  }

  static const _projectOrder = ['type', 'id', 'title', 'team', 'status', 'labels', 'target_date', 'repos', 'updated'];
  static const _milestoneOrder = ['id', 'title', 'status', 'target_date', 'updated'];

  Problem? _setProjectProperty(SetProjectProperty e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final p = ws.project(e.project);
    if (p == null) return _problem('not-found', 'no project ${e.project}', '');
    final team = ws.team(p.teamKey)!;
    if (e.key == 'labels') {
      final labels = e.value is List ? (e.value! as List).map((x) => '$x').toList() : null;
      if (labels == null) return _problem('not-settable', 'labels is a list', p.readme.path);
      for (final l in labels) {
        if (!team.projectLabels.contains(l)) {
          return _problem('label-unknown', '"$l" is not one of ${team.key}\'s project labels', p.readme.path);
        }
      }
      return _setNoteField(p.readme.path, 'labels', labels, _projectOrder);
    }
    final bad = _checkNoteValue(p.readme.path, e.key, e.value, team.projectStatuses, 'project');
    return bad ?? _setNoteField(p.readme.path, e.key, e.value, _projectOrder);
  }

  Problem? _setMilestoneProperty(SetMilestoneProperty e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final p = ws.project(e.project);
    if (p == null) return _problem('not-found', 'no project ${e.project}', '');
    final m = p.milestones[e.milestone];
    if (m == null) return _problem('not-found', 'no milestone ${e.milestone} in ${p.id}', '');
    final bad = _checkNoteValue(m.note.path, e.key, e.value, ws.team(p.teamKey)!.milestoneStatuses, 'milestone');
    return bad ?? _setNoteField(m.note.path, e.key, e.value, _milestoneOrder);
  }

  Problem? _createMilestone(CreateMilestone e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final p = ws.project(e.project);
    if (p == null) return _problem('not-found', 'no project ${e.project}', '');
    final name = e.name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _problem('name-empty', 'a milestone needs a name', '');
    final statuses = ws.team(p.teamKey)!.milestoneStatuses;
    final status = e.status ?? (statuses.isEmpty ? 'Planned' : statuses.first);
    if (!statuses.contains(status)) {
      return _problem('status-unknown', '"$status" is not a milestone status (${statuses.join(', ')})', '');
    }
    final target = e.targetDate;
    if (target != null && !_isoDate.hasMatch(target)) {
      return _problem('date-invalid', 'a target date is YYYY-MM-DD, not "$target"', '');
    }
    final folder = '${p.folder}/Milestones';
    final re = RegExp('^${RegExp.escape(folder)}/M(\\d+) ');
    var max = -1;
    for (final m in p.milestones.values) {
      if (m.number > max) max = m.number;
    }
    for (final path in [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed, for (final c in _extra) c.path]) {
      final m = re.firstMatch(path);
      if (m != null && int.parse(m[1]!) > max) max = int.parse(m[1]!);
    }
    final id = 'M${max + 1}';
    final title = '$id $name';
    final path = '$folder/$id ${sanitizeTitle(name)}.md';
    if (_pathTaken(path)) return _problem('exists', '$path already exists', path);
    final text = [
      '---',
      'id: $id',
      'title: "${title.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"',
      'status: $status',
      'target_date:${target == null ? '' : ' $target'}',
      'updated: ${clock.today()}',
      '---',
      '',
      '# $title',
      '',
      '**Project:** ${pathLink(p.readme.path, '${p.id} ${p.title}')}',
      '',
      '## Goal',
      '',
      '## Exit criteria',
      '- [ ] Every issue in the milestone is In Review or Done.',
      '',
      '## Out of scope',
      '',
      '## Issues',
      '![[${p.folder}/Board.base#$id]]',
      '',
      '## Summary',
      '',
    ].join('\n');
    _extra.add(Create(path, text));
    _editBoard(p, (board) => boardViewNames(board).contains(id) ? board : addBoardView(board, id));
    return null;
  }

  /// Changes [p]'s `Board.base` (as this plan has it so far) with [change]. A project without one, or whose board
  /// wasn't read, is left alone.
  void _editBoard(Project p, String Function(String board) change) {
    final path = p.boardPath;
    final current = path == null ? null : _texts[path] ?? ws.boards[path];
    if (path == null || current == null) return;
    _originals.putIfAbsent(path, () => ws.boards[path]!);
    _texts[path] = change(current);
  }

  Problem? _repairBoard(RepairBoard e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final p = ws.project(e.project);
    if (p == null) return _problem('not-found', 'no project ${e.project}', '');
    if (p.boardPath == null || ws.boards[p.boardPath] == null) {
      return _problem('not-found', '${p.id} has no Board.base', p.folder);
    }
    _editBoard(p, (board) {
      var out = board;
      final folder = boardIssuesFolder(out)?.folder;
      if (folder != null && boardFolderIsStale(p, folder)) out = setBoardIssuesFolder(out, '${p.folder}/Issues');
      for (final m in p.milestones.keys) {
        if (!boardViewNames(out).contains(m)) out = addBoardView(out, m);
      }
      return out;
    });
    return null;
  }

  Problem? _renameMilestone(RenameMilestone e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final p = ws.project(e.project);
    if (p == null) return _problem('not-found', 'no project ${e.project}', '');
    final m = p.milestones[e.milestone];
    if (m == null) return _problem('not-found', 'no milestone ${e.milestone} in ${p.id}', '');
    final name = e.name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _problem('name-empty', 'a milestone needs a name', m.note.path);
    final title = '${m.id} $name';
    final path = m.note.path;
    final problem = _setNoteField(path, 'title', title, _milestoneOrder);
    if (problem != null) return problem;
    final h1 = setH1(parseNote(path, _texts[path]!), title);
    if (h1 is TextRefused) return h1.problem;
    _texts[path] = (h1 as TextOk).text;
    final moved = _relocatePath(path, '${p.folder}/Milestones/${m.id} ${sanitizeTitle(name)}.md');
    if (moved != null) return moved;
    // The header line of each issue in it shows the milestone's title as the link's alias.
    for (final i in ws.issues.values.where((i) => i.projectId == p.id && i.milestone == m.id)) {
      final current = _texts[i.path] ?? ws.notes[i.path]!.text;
      final header = parseNote(i.path, current).headerLine;
      if (header == null || !header.raw.contains('|${m.title}]]')) continue;
      final r = setHeaderLine(parseNote(i.path, current), header.raw.replaceAll('|${m.title}]]', '|$title]]'));
      if (r is TextOk) {
        _originals.putIfAbsent(i.path, () => ws.notes[i.path]!.text);
        _texts[i.path] = r.text;
      }
    }
    return null;
  }

  static const _teamOrder = [
    'type', 'key', 'name', 'format', 'statuses', 'resolves_blockers', 'agent_forbidden_statuses', //
    'claim_ttl_hours', 'labels', 'project_statuses', 'project_labels', 'milestone_statuses', 'document_statuses', //
    'document_final_statuses', 'members', 'agents', 'updated',
  ];

  Problem? _setTeamList(SetTeamList e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final team = ws.team(e.team);
    if (team == null) return _problem('not-found', 'no team ${e.team}', '');
    final path = team.readme.path;
    const keys = [
      'statuses', 'labels', 'project_statuses', 'project_labels', 'milestone_statuses', 'document_statuses', //
      'document_final_statuses',
    ];
    if (!keys.contains(e.key)) return _problem('not-settable', '${e.key} is not set by this edit', path);
    final isStatus = e.key.endsWith('statuses');
    final forProjects = e.key.startsWith('project_');
    final forMilestones = e.key.startsWith('milestone_');
    final forDocuments = e.key.startsWith('document_');
    final finals = e.key == 'document_final_statuses';
    final what =
        '${forProjects ? 'project ' : (forMilestones ? 'milestone ' : (forDocuments ? 'document ' : ''))}'
        '${isStatus ? 'status' : 'label'}';
    final values = [for (final v in e.values) v.replaceAll(RegExp(r'\s+'), ' ').trim()];
    if (values.any((v) => v.isEmpty)) return _problem('value-empty', 'a $what needs a name', path);
    final seen = <String>{};
    for (final v in values) {
      if (!seen.add(v.toLowerCase())) return _problem('duplicate', '"$v" is in the list twice', path);
    }
    if (isStatus && !finals && values.isEmpty) return _problem('value-empty', 'a team needs at least one $what', path);
    final old = switch (e.key) {
      'statuses' => team.statuses,
      'labels' => team.labels,
      'project_statuses' => team.projectStatuses,
      'milestone_statuses' => team.milestoneStatuses,
      'document_statuses' => team.documentStatuses,
      'document_final_statuses' => team.documentFinalStatuses,
      _ => team.projectLabels,
    };
    for (final MapEntry(key: from, value: to) in e.renames.entries) {
      if (!old.contains(from)) return _problem('not-found', '"$from" is not one of ${team.key}\'s ${e.key}', path);
      if (!values.contains(to)) return _problem('not-found', '"$to" is not in the new list', path);
    }
    final kept = {...values, ...e.renames.keys};
    final dropped = [
      for (final v in old)
        if (!kept.contains(v)) v,
    ];
    if (forProjects) return _setProjectList(e, team, values, dropped, path, isStatus);
    if (forMilestones) return _setMilestoneStatuses(e, team, values, dropped, path);
    if (finals) return _setDocumentFinalStatuses(e, team, values, path);
    if (forDocuments) return _setDocumentStatuses(e, team, values, dropped, path);
    final issues = ws.issues.values.where((i) => i.teamKey == team.key).toList();
    if (isStatus) {
      for (final b in builtinStatuses.where(old.contains)) {
        if (e.renames.containsKey(b) || dropped.contains(b)) {
          return _problem('status-builtin', '"$b" is built in: TickifyAI\'s rules rely on it, so it stays', path);
        }
      }
      for (final d in dropped) {
        final n = issues.where((i) => i.status == d).length;
        if (n > 0) {
          return _problem(
            'status-in-use',
            '$n issue${n == 1 ? ' is' : 's are'} "$d": move ${n == 1 ? 'it' : 'them'} first',
            path,
          );
        }
      }
    }
    // The issues: renamed values follow; dropped labels go.
    for (final i in issues) {
      final Problem? p;
      if (isStatus) {
        final to = e.renames[i.status];
        if (to == null) continue;
        p = _onIssue(i.id, (i, n) => setField(n, 'status', to, order: _order(i)));
      } else {
        if (!i.labels.any((l) => e.renames.containsKey(l) || dropped.contains(l))) continue;
        final labels = [
          for (final l in i.labels)
            if (!dropped.contains(l)) e.renames[l] ?? l,
        ];
        p = _onIssue(i.id, (i, n) => setField(n, 'labels', labels, order: _order(i)));
      }
      if (p != null) return p;
    }
    // The team README: the list, and the status lists that name renamed or dropped statuses.
    var text = _texts[path] ?? team.readme.text;
    TextResult set(String key, Object? value) => setField(parseNote(path, text), key, value, order: _teamOrder);
    final updates = <String, Object?>{e.key: values};
    if (isStatus) {
      for (final (key, list) in [
        ('resolves_blockers', team.resolvesBlockers),
        ('agent_forbidden_statuses', team.agentForbiddenStatuses),
      ]) {
        if (team.readme.fields[key] == null) continue;
        final next = [
          for (final s in list)
            if (!dropped.contains(s)) e.renames[s] ?? s,
        ];
        if (next.join('\n') != list.join('\n')) updates[key] = next;
      }
    }
    updates['updated'] = clock.today();
    for (final MapEntry(:key, :value) in updates.entries) {
      final r = set(key, value);
      if (r is TextRefused) return r.problem;
      text = (r as TextOk).text;
    }
    _originals.putIfAbsent(path, () => team.readme.text);
    _texts[path] = text;
    return null;
  }

  /// [SetTeamList] for `project_statuses` / `project_labels`: the team's projects follow renames, a dropped status
  /// must be unused, a dropped label leaves the projects that had it.
  Problem? _setProjectList(
    SetTeamList e,
    Team team,
    List<String> values,
    List<String> dropped,
    String path,
    bool isStatus,
  ) {
    final projects = ws.projects.values.where((p) => p.teamKey == team.key).toList();
    if (isStatus) {
      for (final d in dropped) {
        final n = projects.where((p) => p.status == d).length;
        if (n > 0) {
          return _problem(
            'status-in-use',
            '$n project${n == 1 ? ' is' : 's are'} "$d": move ${n == 1 ? 'it' : 'them'} first',
            path,
          );
        }
      }
    }
    for (final p in projects) {
      final Problem? problem;
      if (isStatus) {
        final to = e.renames[p.status];
        if (to == null) continue;
        problem = _setNoteField(p.readme.path, 'status', to, _projectOrder);
      } else {
        if (!p.labels.any((l) => e.renames.containsKey(l) || dropped.contains(l))) continue;
        problem = _setNoteField(p.readme.path, 'labels', [
          for (final l in p.labels)
            if (!dropped.contains(l)) e.renames[l] ?? l,
        ], _projectOrder);
      }
      if (problem != null) return problem;
    }
    return _setNoteField(path, e.key, values, _teamOrder);
  }

  /// [SetTeamList] for `milestone_statuses`: the milestones of the team's projects follow renames; a dropped status
  /// must be unused.
  Problem? _setMilestoneStatuses(SetTeamList e, Team team, List<String> values, List<String> dropped, String path) {
    final milestones = [for (final p in ws.projects.values.where((p) => p.teamKey == team.key)) ...p.milestones.values];
    for (final d in dropped) {
      final n = milestones.where((m) => m.status == d).length;
      if (n > 0) {
        return _problem(
          'status-in-use',
          '$n milestone${n == 1 ? ' is' : 's are'} "$d": move ${n == 1 ? 'it' : 'them'} first',
          path,
        );
      }
    }
    for (final m in milestones) {
      final to = e.renames[m.status];
      if (to == null) continue;
      final problem = _setNoteField(m.note.path, 'status', to, _milestoneOrder);
      if (problem != null) return problem;
    }
    return _setNoteField(path, e.key, values, _teamOrder);
  }

  /// [SetTeamList] for `document_statuses`: the team's documents follow renames (one without a `status` is in the
  /// first, so it follows that one's), a dropped status must be unused, and `document_final_statuses` follows both.
  Problem? _setDocumentStatuses(SetTeamList e, Team team, List<String> values, List<String> dropped, String path) {
    final docs = teamDocuments(ws, team).toList();
    for (final d in dropped) {
      final n = docs.where((doc) => documentStatus(teamDocumentWorkflow(team), doc) == d).length;
      if (n > 0) {
        return _problem(
          'status-in-use',
          '$n document${n == 1 ? ' is' : 's are'} "$d": move ${n == 1 ? 'it' : 'them'} first',
          path,
        );
      }
    }
    final finals = [
      for (final s in team.documentFinalStatuses)
        if (!dropped.contains(s)) e.renames[s] ?? s,
    ];
    if (finals.contains(values.first)) return _firstIsFinal(values.first, path);
    for (final doc in docs) {
      final to = e.renames[doc.string('status')];
      if (to == null) continue;
      final problem = _setDocumentField(doc, 'status', to);
      if (problem != null) return problem;
    }
    final problem = _setNoteField(path, e.key, values, _teamOrder);
    if (problem != null) return problem;
    // Written when it is in the README already, or when a reader would assume something else without it.
    final assumed = [
      for (final s in defaultDocumentFinalStatuses)
        if (values.contains(s)) s,
    ];
    if (team.readme.fields['document_final_statuses'] == null && finals.join('\n') == assumed.join('\n')) return null;
    return _setNoteField(path, 'document_final_statuses', finals, _teamOrder);
  }

  /// [SetTeamList] for `document_final_statuses`: some of the team's document statuses, kept in workflow order.
  Problem? _setDocumentFinalStatuses(SetTeamList e, Team team, List<String> values, String path) {
    if (e.renames.isNotEmpty) return _problem('not-settable', 'rename a status in document_statuses', path);
    for (final v in values) {
      if (!team.documentStatuses.contains(v)) {
        return _problem('not-found', '"$v" is not one of ${team.key}\'s document statuses', path);
      }
    }
    final first = team.documentStatuses.firstOrNull;
    if (first != null && values.contains(first)) return _firstIsFinal(first, path);
    return _setNoteField(path, e.key, [
      for (final s in team.documentStatuses)
        if (values.contains(s)) s,
    ], _teamOrder);
  }

  Problem _firstIsFinal(String status, String path) => _problem(
    'status-first-final',
    'new documents start in "$status", so it can\'t be final: move another status first',
    path,
  );

  Problem? _initWorkspace(InitWorkspace e) {
    if (ws.info.writable) return _problem('already-workspace', 'this folder is a TickifyAI workspace already', '');
    final title = e.title.replaceAll(RegExp(r'\s+'), ' ').trim();
    final quoted = '"${title.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final n = ws.notes['README.md'];
    if (n == null) {
      _extra.add(
        Create(
          'README.md',
          [
            '---',
            'type: workspace',
            'title: $quoted',
            'format: $formatVersion',
            'updated: ${clock.today()}',
            '---',
            '',
            '# $title',
            '',
            'A TickifyAI workspace: each top-level folder with a team README is a team.',
            '',
          ].join('\n'),
        ),
      );
      return null;
    }
    final type = n.string('type');
    if (type != null && type != 'workspace') {
      return _problem('not-convertible', 'README.md is a $type note, not a workspace README', 'README.md');
    }
    final format = n.integer('format');
    if (format != null && format > formatVersion) {
      return _problem(
        'format-newer',
        'format $format is newer than this TickifyAI supports: update TickifyAI',
        'README.md',
      );
    }
    String text;
    if (n.frontmatterEnd == null) {
      // No frontmatter: put it on top, every line of the README kept below it.
      text =
          '---\ntype: workspace\ntitle: $quoted\nformat: $formatVersion\nupdated: ${clock.today()}\n---\n\n${n.text}';
    } else {
      text = n.text;
      for (final (k, v) in [
        ('type', 'workspace'),
        if (n.string('title') == null && title.isNotEmpty) ('title', title),
        ('format', formatVersion),
      ]) {
        if (k == 'type' && type == 'workspace') continue;
        final r = setField(parseNote('README.md', text), k, v, order: const ['type', 'title', 'format', 'updated']);
        if (r is TextRefused) return r.problem;
        text = (r as TextOk).text;
      }
    }
    _originals.putIfAbsent('README.md', () => n.text);
    _texts['README.md'] = text;
    return null;
  }

  /// The team whose own templates (`<Team>/Templates/…`, not a project's) include [path], if it is one.
  Team? _teamOfTemplate(String path) {
    if (ws.notes[path]?.kind != NoteKind.template) return null;
    return ws.teams.values.where((t) => path.startsWith('${t.folder}/Templates/')).firstOrNull;
  }

  /// Files to delete: path → the text they must still have.
  final _deletes = <String, String>{};

  Problem? _createTemplate(CreateTemplate e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final team = ws.team(e.team);
    if (team == null) return _problem('not-found', 'no team ${e.team}', '');
    final String path, text;
    switch (e.kind) {
      case 'project':
        path = projectTemplatePath(team);
        text = defaultProjectTemplate;
      case 'issue':
        path = '${team.folder}/Templates/Issue.md';
        text = _triageTemplate(team.key);
      case 'document':
        final name = sanitizeTitle((e.name ?? '').replaceAll(RegExp(r'\s+'), ' ').trim());
        if (name.isEmpty || name.startsWith('.')) return _problem('name-empty', 'a template needs a name', '');
        path = '${team.folder}/Templates/Documents/$name.md';
        text = defaultDocumentTemplate;
      case 'recurring':
        // A weekly issue from today on (F-38): no day before it is made.
        final title = (e.name ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
        final name = sanitizeTitle(title);
        if (name.isEmpty || name.startsWith('.')) return _problem('name-empty', 'a recurring issue needs a name', '');
        path = '${team.folder}/$recurringFolder/$name.md';
        final today = clock.today();
        text =
            '---\nrecurs: weekly on Mon\npriority: 3\nlabels: []\ncreated: $today\nupdated: $today\n---\n\n# $title\n\n'
            '## Why\n\n## Acceptance criteria\n\n';
      default:
        return _problem(
          'not-settable',
          'a template is a document, project, issue or recurring template, not "${e.kind}"',
          '',
        );
    }
    if (_pathTaken(path)) return _problem('exists', '$path already exists', path);
    _extra.add(Create(path, text));
    return null;
  }

  Problem? _deleteTemplate(DeleteTemplate e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final team = _teamOfTemplate(e.path);
    if (team == null) return _problem('not-template', '${e.path} is not one of a team\'s templates', e.path);
    _deletes[e.path] = _texts[e.path] ?? ws.notes[e.path]!.text;
    return null;
  }

  Problem? _renameTemplate(RenameTemplate e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final team = _teamOfTemplate(e.path);
    // Document templates and recurring ones (F-38) are named by their files.
    final folder = team == null
        ? null
        : [
            '${team.folder}/Templates/Documents',
            '${team.folder}/$recurringFolder',
          ].where((f) => e.path.startsWith('$f/') && !e.path.substring(f.length + 1).contains('/')).firstOrNull;
    if (team == null || folder == null) {
      return _problem('not-template', '${e.path} is not one of a team\'s document or recurring templates', e.path);
    }
    final name = sanitizeTitle(e.name.replaceAll(RegExp(r'\s+'), ' ').trim());
    if (name.isEmpty || name.startsWith('.')) return _problem('name-empty', 'a template needs a name', e.path);
    final to = '$folder/$name.md';
    if (to != e.path && _pathTaken(to)) return _problem('exists', '$to already exists', to);
    return _relocatePath(e.path, to);
  }

  // -------------------------------------------------------------------------------------------------------------
  // The Library (F-37) and documents

  /// The name a document or folder gets from [raw]: spaces collapsed, unsafe characters replaced; or why it can't.
  (String, Problem?) _entryName(String raw, String what, String path) {
    final name = sanitizeTitle(raw.replaceAll(RegExp(r'\s+'), ' ').trim());
    if (name.isEmpty) return ('', _problem('name-empty', '$what needs a name', path));
    if (name.startsWith('.')) return ('', _problem('name-invalid', '"$raw" cannot be a file or folder name', path));
    return (name, null);
  }

  static String _parentOf(String path) {
    final i = path.lastIndexOf('/');
    return i < 0 ? '' : path.substring(0, i);
  }

  static String _join(String folder, String name) => folder.isEmpty ? name : '$folder/$name';

  /// Whether a folder (case-insensitively) is at [path]: listed, implied by a file, or made by this plan.
  bool _folderExists(String path) {
    final low = path.toLowerCase();
    return ws.folders.any((f) => f.toLowerCase() == low) ||
        _makeFolders.any((f) => f.toLowerCase() == low) ||
        _folderTaken(path);
  }

  /// Whether [path] is a folder in a library (not a library itself).
  bool _isLibraryFolder(String path) =>
      isLibraryPath(path) && !isLibraryRoot(path) && !path.split('/').contains('..') && ws.hasFolder(path);

  /// Whether [path] is a library things can go in: the workspace's, or an existing team's (F-37).
  bool _isLibrary(String path) =>
      path == libraryFolder ||
      ws.teams.values.any((t) => teamLibrary(t) == path) ||
      ws.projects.values.any((p) => projectLibrary(p) == path);

  /// Where something named [name] goes when deleted: `.trash/<YYYY-MM-DD HHMMSS> <name>` (F-37).
  String _trashPath(String name) {
    final iso = clock.isoNow();
    final stamp = '${iso.substring(0, 10)} ${iso.substring(11, 19).replaceAll(':', '')}';
    var path = '.trash/$stamp $name';
    for (var k = 2; _trashed.contains(path.toLowerCase()); k++) {
      path = '.trash/$stamp-$k $name'; // two of the same name deleted in one step
    }
    _trashed.add(path.toLowerCase());
    return path;
  }

  final _trashed = <String>{};

  Problem? _createFolder(CreateFolder e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final parent = e.parent.replaceAll(RegExp(r'/+$'), '');
    final known = _isLibrary(parent) || ws.hasFolder(parent) || _makeFolders.contains(parent);
    if (!isLibraryPath(parent) || parent.split('/').contains('..') || !known) {
      return _problem(
        'not-library',
        'folders are made in a library ($libraryFolder, or a team\'s), not $parent',
        parent,
      );
    }
    final (name, problem) = _entryName(e.name, 'a folder', parent);
    if (problem != null) return problem;
    final path = '$parent/$name';
    if (_folderExists(path) || _pathTaken(path)) return _problem('exists', 'there is already "$name" in $parent', path);
    _makeFolders.add(path);
    return null;
  }

  Problem? _renameDocument(RenameDocument e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final n = ws.notes[e.path];
    if (n == null) return _problem('not-found', 'no note ${e.path}', e.path);
    if (n.kind != NoteKind.document) return _problem('not-document', '${e.path} is not a document', e.path);
    final (name, problem) = _entryName(e.name, 'a document', e.path);
    if (problem != null) return problem;
    final to = _join(_parentOf(e.path), '$name.md');
    if (to == e.path) return null;
    if (to.toLowerCase() != e.path.toLowerCase() && _pathTaken(to)) {
      return _problem('exists', 'there is already a document "$name" there', to);
    }
    // Its `# Title`, when that is the name it had, follows (F-9).
    final oldName = e.path.split('/').last.replaceFirst(RegExp(r'\.md$'), '');
    final current = _texts[e.path] ?? n.text;
    final note = parseNote(e.path, current);
    if (note.h1 != null && sanitizeTitle(note.h1!) == oldName) {
      final r = setH1(note, e.name.replaceAll(RegExp(r'\s+'), ' ').trim());
      if (r is TextOk) {
        var text = r.text;
        if (note.fields['updated'] != null) {
          final dated = setField(parseNote(e.path, text), 'updated', clock.today());
          if (dated is TextOk) text = dated.text;
        }
        _originals.putIfAbsent(e.path, () => n.text);
        _texts[e.path] = text;
      }
    }
    return _relocatePath(e.path, to);
  }

  Problem? _deleteDocument(DeleteDocument e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final n = ws.notes[e.path];
    if (n == null) return _problem('not-found', 'no note ${e.path}', e.path);
    if (n.kind != NoteKind.document) return _problem('not-document', '${e.path} is not a document', e.path);
    _moves[e.path] = _trashPath(e.path.split('/').last);
    return null;
  }

  Problem? _renameFolder(RenameFolder e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    if (!_isLibraryFolder(e.path)) return _problem('not-library-folder', '${e.path} is not a library folder', e.path);
    final (name, problem) = _entryName(e.name, 'a folder', e.path);
    if (problem != null) return problem;
    final to = _join(_parentOf(e.path), name);
    if (to == e.path) return null;
    if (to.toLowerCase() != e.path.toLowerCase() && (_folderExists(to) || _pathTaken(to))) {
      return _problem('exists', 'there is already "$name" there', to);
    }
    final inside = '${e.path}/';
    _rewriteLinksTo({
      for (final path in [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed])
        if (path.startsWith(inside)) path: '$to/${path.substring(inside.length)}',
    });
    _folderMoves.add((e.path, to));
    return null;
  }

  Problem? _moveToFolder(MoveToFolder e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final into = e.folder.replaceAll(RegExp(r'/+$'), '');
    if (!_isLibrary(into) && !_isLibraryFolder(into)) {
      return _problem('not-library', 'things are moved into a library or a folder in one, not $into', into);
    }
    final name = e.path.split('/').last;
    final to = '$into/$name';
    if (_parentOf(e.path) == into) return null; // already there
    final isDocument = ws.notes[e.path]?.kind == NoteKind.document && isLibraryPath(e.path);
    if (isDocument) {
      if (_pathTaken(to)) return _problem('exists', 'there is already a document "$name" in $into', to);
      return _relocatePath(e.path, to);
    }
    if (!_isLibraryFolder(e.path)) {
      return _problem('not-library', '${e.path} is not a document or folder in a library', e.path);
    }
    if (into == e.path || into.startsWith('${e.path}/')) {
      return _problem('into-itself', 'a folder cannot go inside itself', e.path);
    }
    if (_folderExists(to) || _pathTaken(to)) return _problem('exists', 'there is already "$name" in $into', to);
    final inside = '${e.path}/';
    _rewriteLinksTo({
      for (final path in [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed])
        if (path.startsWith(inside)) path: '$to/${path.substring(inside.length)}',
    });
    _folderMoves.add((e.path, to));
    return null;
  }

  Problem? _deleteFolder(DeleteFolder e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    if (!_isLibraryFolder(e.path)) return _problem('not-library-folder', '${e.path} is not a library folder', e.path);
    _folderMoves.add((e.path, _trashPath(e.path.split('/').last)));
    return null;
  }

  Problem? _moveResourcesToLibrary(MoveResourcesToLibrary e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final project = ws.project(e.owner), team = ws.team(e.owner);
    if (project == null && team == null) return _problem('not-found', 'no team or project ${e.owner}', '');
    final folder = project?.folder ?? team!.folder;
    final from = '$folder/Resources', to = project != null ? projectLibrary(project) : teamLibrary(team!);
    final inside = '$from/';
    final paths = [
      for (final path in [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed])
        if (path.startsWith(inside)) path,
    ];
    final folders = [
      for (final f in ws.folders)
        if (f.startsWith(inside)) f,
    ];
    if (paths.isEmpty && folders.isEmpty) return _problem('nothing-to-move', '$from has nothing in it', from);
    final movedTo = {for (final path in paths) path: '$to/${path.substring(inside.length)}'};
    if (!_folderExists(to) && !_pathTaken(to)) {
      // No Library yet: the folder becomes it.
      _rewriteLinksTo(movedTo);
      _folderMoves.add((from, to));
      return null;
    }
    // Into the Library there is: each thing at the top of Resources/ goes in by name.
    final top = <String>{
      for (final path in [...paths, ...folders]) path.substring(inside.length).split('/').first,
    };
    for (final name in top) {
      if (_pathTaken('$to/$name') || _folderExists('$to/$name')) {
        return _problem('exists', 'there is already "$name" in $to: rename one of them first', '$to/$name');
      }
    }
    _rewriteLinksTo(movedTo);
    for (final name in top.toList()..sort()) {
      if (paths.contains('$from/$name')) {
        _moves['$from/$name'] = '$to/$name';
      } else {
        _folderMoves.add(('$from/$name', '$to/$name'));
      }
    }
    return null;
  }

  bool _pathTaken(String path) {
    final low = path.toLowerCase();
    return _extra.any((c) => c.path.toLowerCase() == low) ||
        [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed].any((p) => p.toLowerCase() == low);
  }

  bool _folderTaken(String folder) {
    final low = '${folder.toLowerCase()}/';
    return _extra.any((c) => c.path.toLowerCase().startsWith(low)) ||
        [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed].any((p) => p.toLowerCase().startsWith(low));
  }

  static final _plainYaml = RegExp(r'^[A-Za-z][A-Za-z0-9 ._()/+-]*$');
  static final _yamlWord = RegExp(r'^(true|false|null|yes|no|on|off)$', caseSensitive: false);

  /// YAML for a text value: plain when safe, else double-quoted.
  static String _yaml(String v) => _plainYaml.hasMatch(v) && !v.endsWith(' ') && !_yamlWord.hasMatch(v)
      ? v
      : '"${v.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

  static List<String> _yamlList(String key, List<String> items) =>
      items.isEmpty ? ['$key: []'] : ['$key:', for (final i in items) '  - ${_yaml(i)}'];

  Problem? _requireWritable() =>
      ws.info.writable ? null : _problem('read-only', ws.info.notWritableReason ?? 'this workspace is read-only', '');

  Problem? _createTeam(CreateTeam e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final name = e.name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _problem('name-empty', 'a team needs a name', '');
    if (!RegExp(r'^[A-Z]{2,6}$').hasMatch(e.key)) {
      return _problem('team-key-invalid', 'a team key is 2–6 capital letters, not "${e.key}"', '');
    }
    final keyTaken =
        ws.teams.containsKey(e.key) ||
        _extra.any((c) => c.path.endsWith('/README.md') && c.text.contains('\nkey: ${e.key}\n'));
    if (keyTaken) return _problem('team-key-taken', 'there is already a team with the key ${e.key}', '');
    final folder = sanitizeTitle(name);
    if (folder.isEmpty || folder.startsWith('.')) {
      return _problem('name-invalid', '"$name" cannot be a folder name', '');
    }
    if (isReservedTopLevel(folder)) {
      return _problem('name-reserved', 'a team\'s name cannot start with _: those folders are TickifyAI\'s (F-5)', '');
    }
    if (_folderTaken(folder) || _pathTaken(folder)) {
      return _problem('exists', 'a folder named "$folder" already exists in the workspace', folder);
    }
    final who = actor;
    final members = e.members.isNotEmpty
        ? e.members
        : who is Human
        ? [who.member]
        : const <String>[];
    if (members.isEmpty) return _problem('members-empty', 'a team needs at least one member (its lead)', '');
    final text = [
      '---',
      'type: team',
      'key: ${e.key}',
      'name: ${_yaml(name)}',
      'format: ${ws.info.format ?? 1}',
      ..._yamlList('statuses', defaultTeamStatuses),
      ..._yamlList('resolves_blockers', const ['In Review', 'Done', 'Canceled']),
      ..._yamlList('agent_forbidden_statuses', const ['Done']),
      'claim_ttl_hours: 8',
      ..._yamlList('labels', e.labels),
      ..._yamlList('project_statuses', defaultProjectStatuses),
      ..._yamlList('project_labels', const []),
      ..._yamlList('milestone_statuses', defaultMilestoneStatuses),
      ..._yamlList('document_statuses', defaultDocumentStatuses),
      ..._yamlList('document_final_statuses', defaultDocumentFinalStatuses),
      ..._yamlList('members', members),
      ..._yamlList('agents', e.agents),
      'updated: ${clock.today()}',
      '---',
      '',
      '# $name (${e.key})',
      '',
      'What this team owns, and how it works.',
      '',
    ].join('\n');
    _extra.add(Create('$folder/README.md', text));
    return null;
  }

  Problem? _createProject(CreateProject e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final team = ws.team(e.team);
    if (team == null) return _problem('not-found', 'no team ${e.team}', '');
    final title = e.title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.isEmpty) return _problem('title-empty', 'a project needs a title', '');
    final status = e.status ?? (team.projectStatuses.isEmpty ? 'Backlog' : team.projectStatuses.first);
    if (!team.projectStatuses.contains(status)) {
      return _problem(
        'status-unknown',
        '"$status" is not one of ${team.key}\'s project statuses (${team.projectStatuses.join(', ')})',
        '',
      );
    }
    final target = e.targetDate;
    if (target != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(target)) {
      return _problem('date-invalid', 'a target date is YYYY-MM-DD, not "$target"', '');
    }
    final projects = '${team.folder}/Projects';
    final re = RegExp('^${RegExp.escape(projects)}/P-${team.key}-(\\d{3,}) ');
    var max = 0;
    for (final path in [...ws.notes.keys, ...ws.otherPaths, ...ws.unparsed, for (final c in _extra) c.path]) {
      final m = re.firstMatch(path);
      if (m != null && int.parse(m[1]!) > max) max = int.parse(m[1]!);
    }
    final id = 'P-${team.key}-${(max + 1).toString().padLeft(3, '0')}';
    final folder = '$projects/$id ${sanitizeTitle(title)}';
    final readme = [
      '---',
      'type: project',
      'id: $id',
      'title: "${title.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"',
      'team: ${team.key}',
      'status: $status',
      'target_date:${target == null ? '' : ' $target'}',
      'repos: []',
      'updated: ${clock.today()}',
      '---',
      '',
    ].join('\n');
    // The overview: the team's project template, else the built-in outline.
    final custom = ws.notes[projectTemplatePath(team)];
    final overview = withHeading(
      fillTemplate(custom == null ? defaultProjectTemplate : noteBodyText(custom), {
        'id': id,
        'title': title,
        'team': team.name,
        'date': clock.today(),
      }),
      '$id $title',
    );
    _extra.add(Create('$folder/README.md', '$readme\n$overview', unique: '$id ', within: [projects]));
    _extra.add(Create('$folder/Board.base', _board(folder)));
    // Its issues start from the team's issue template, else the built-in one.
    final issueTemplate = ws.notes['${team.folder}/Templates/Issue.md'];
    _extra.add(Create('$folder/Templates/Issue.md', issueTemplate?.text ?? _triageTemplate(team.key)));
    return null;
  }

  String _board(String folder) =>
      '''
filters:
  and:
    - file.inFolder("${folder.replaceAll('"', r'\"')}/Issues")
formulas:
  priority_name: if(priority == 1, "Urgent", if(priority == 2, "High", if(priority == 3, "Medium", if(priority == 4, "Low", "None"))))
views:
  - type: table
    name: Active
    filters:
      or:
        - status == "In Progress"
        - status == "In Review"
    order:
      - file.name
      - status
      - formula.priority_name
      - labels
    sort:
      - property: file.name
        direction: ASC
  - type: table
    name: All
    order:
      - file.name
      - type
      - status
      - formula.priority_name
      - labels
    sort:
      - property: file.name
        direction: ASC
''';

  /// Where a document's keys go (F-6, F-39).
  static const _documentOrder = ['aliases', 'status', 'version', 'supersedes', 'created', 'updated'];

  Problem? _setDocumentStatus(SetDocumentStatus e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final n = ws.notes[e.path];
    if (n == null) return _problem('not-found', 'no note ${e.path}', e.path);
    final workflow = documentWorkflow(ws, n);
    if (workflow == null) {
      return _problem(
        'not-reviewable',
        '${e.path} is not in a library or a project, the documents that have a status',
        e.path,
      );
    }
    final rule = checkDocumentStatusChange(workflow, n, e.status, actor);
    if (rule is Refused) return rule.problem;
    if (n.string('status') == e.status) return null;
    if (supersededDocuments(ws)[e.path] case final newer?) {
      return _problem(
        'document-superseded',
        '${e.path} is superseded by ${newer.path}: its status stays as it was decided',
        e.path,
      );
    }
    return _setDocumentField(n, 'status', e.status);
  }

  Problem? _newDocumentVersion(NewDocumentVersion e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final n = ws.notes[e.path];
    if (n == null) return _problem('not-found', 'no note ${e.path}', e.path);
    final workflow = documentWorkflow(ws, n);
    if (workflow == null) {
      return _problem(
        'not-reviewable',
        '${e.path} is not in a library or a project, the documents that have versions',
        e.path,
      );
    }
    if (supersededDocuments(ws)[e.path] case final newer?) {
      return _problem('document-superseded', '${e.path} already has a newer version: ${newer.path}', e.path);
    }
    if (!isFinalDocument(ws, e.path)) {
      return _problem(
        'document-not-final',
        '${e.path} is ${documentStatus(workflow, n)}: a new version comes once it is final (${workflow.finalStatuses.join(', ')})',
        e.path,
      );
    }
    final version = documentVersion(n);
    final next = nextDocumentVersion(version, major: e.major);
    if (next == null) return _problem('version-invalid', 'version "$version" is not <major>.<minor>', e.path);
    // The version decided keeps its text, under its versioned name; links to it follow it.
    final stem = e.path.substring(0, e.path.length - 3);
    final old = '$stem $version.md';
    if (_pathTaken(old)) return _problem('exists', '$old already exists', old);
    final moved = _relocatePath(e.path, old);
    if (moved != null) return moved;
    // The new version: the same text, back to the first status, with the next version and a link to the one before.
    var text = n.text;
    if (parseNote(e.path, text).frontmatterEnd == null) {
      final nl = n.crlf ? '\r\n' : '\n';
      text = '---$nl---$nl${text.startsWith(nl) || text.isEmpty ? '' : nl}$text';
    }
    if (parseNote(e.path, text).fields['aliases'] != null) {
      // Its aliases stay with the version they named.
      final r = removeField(parseNote(e.path, text), 'aliases');
      if (r is TextRefused) return r.problem;
      text = (r as TextOk).text;
    }
    final today = clock.today();
    for (final (k, v) in [
      ('status', workflow.first),
      ('version', next),
      ('supersedes', pathLink(old, old.split('/').last.replaceFirst(RegExp(r'\.md$'), ''))),
      ('created', today),
      ('updated', today),
    ]) {
      final r = setField(parseNote(e.path, text), k, v, order: _documentOrder);
      if (r is TextRefused) return r.problem;
      text = (r as TextOk).text;
    }
    _afterMoves.add(Create(e.path, text));
    return null;
  }

  /// Sets [key] of document [n] to [value]: frontmatter is added when it has none, and `updated` set when it has one
  /// (F-6).
  Problem? _setDocumentField(Note n, String key, Object? value) {
    final path = n.path;
    var text = _texts[path] ?? n.text;
    var note = parseNote(path, text);
    if (note.frontmatterEnd == null) {
      final nl = note.crlf ? '\r\n' : '\n';
      text = '---$nl---$nl${text.startsWith(nl) || text.isEmpty ? '' : nl}$text';
      note = parseNote(path, text);
    }
    for (final (k, v) in [(key, value), if (note.fields['updated'] != null) ('updated', clock.today())]) {
      final r = setField(parseNote(path, text), k, v, order: _documentOrder);
      if (r is TextRefused) return r.problem;
      text = (r as TextOk).text;
    }
    _originals.putIfAbsent(path, () => n.text);
    _texts[path] = text;
    return null;
  }

  Problem? _createDocument(CreateDocument e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final folder = e.folder.replaceAll(RegExp(r'/+$'), '');
    final roots = [
      libraryFolder,
      for (final t in ws.teams.values) teamLibrary(t),
      for (final p in ws.projects.values) projectLibrary(p),
    ];
    if (!roots.any((r) => folder == r || folder.startsWith('$r/')) || folder.split('/').contains('..')) {
      return _problem(
        'not-resources',
        "documents live in a library (the workspace's, a team's or a project's), not $folder",
        folder,
      );
    }
    final title = e.title.replaceAll(RegExp(r'\s+'), ' ').trim();
    final name = sanitizeTitle(title);
    if (name.isEmpty) return _problem('title-empty', 'a document needs a title', '');
    if (name.startsWith('.')) return _problem('title-invalid', '"$title" cannot be a file name', '');
    final path = '$folder/$name.md';
    if (_pathTaken(path)) return _problem('exists', 'there is already a document "$name" in $folder', path);
    final body = e.body;
    final today = clock.today();
    var text = '# $title\n${body == null ? '' : '\n${body.endsWith('\n') ? body : '$body\n'}'}';
    if (e.template != null) {
      final team = ws.teams.values.where((t) => folder.startsWith('${t.folder}/')).firstOrNull;
      final tpl = ws.notes[e.template!];
      if (team == null || tpl == null || !documentTemplates(ws, team.key).contains(tpl)) {
        return _problem('not-template', '${e.template} is not a document template of this team', e.template!);
      }
      text = withHeading(fillTemplate(noteBodyText(tpl), {'title': title, 'date': today, 'team': team.name}), title);
    }
    // A document starts in its workflow's first status, at version 1.0 (F-39, F-40).
    final workflow = documentWorkflowAt(ws, path);
    final status = workflow == null ? '' : 'status: ${yamlScalar(workflow.first)}\nversion: "1.0"\n';
    _extra.add(Create(path, '---\n${status}created: $today\nupdated: $today\n---\n\n$text'));
    return null;
  }

  Problem? _writeBody(WriteBody e) {
    final blocked = _requireWritable();
    if (blocked != null) return blocked;
    final n = ws.notes[e.path];
    if (n == null) return _problem('not-found', 'no note ${e.path}', e.path);
    const editable = {NoteKind.document, NoteKind.projectReadme, NoteKind.teamReadme, NoteKind.milestone};
    if (!editable.contains(n.kind) && _teamOfTemplate(e.path) == null) {
      return _problem('not-editable', '${e.path} is not a document, README or milestone', e.path);
    }
    if (e.baseHash != null && e.baseHash != n.hash) {
      return _problem('note-changed', '${e.path} changed on disk since it was opened', e.path);
    }
    if (isFinalDocument(ws, e.path)) {
      return _problem(
        'document-final',
        '${e.path} is ${documentStatus(documentWorkflow(ws, n)!, n)}, which is final: it is read-only (set another status to edit it)',
        e.path,
      );
    }
    final lines = n.text.split('\n');
    final end = n.frontmatterEnd;
    final head = end == null ? '' : '${lines.take(end + 1).join('\n')}\n';
    final body = n.crlf ? e.body.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n') : e.body.replaceAll('\r\n', '\n');
    var text = '$head$body';
    // A note that keeps `updated` gets today's date; nothing else in the frontmatter changes.
    if (n.fields['updated'] != null) {
      final r = setField(parseNote(e.path, text), 'updated', clock.today());
      if (r is TextOk) text = r.text;
    }
    _originals.putIfAbsent(e.path, () => n.text);
    _texts[e.path] = text;
    return null;
  }

  String _fromTemplate(IssueTemplate t) {
    final n = parseNote(t.path, '---\n${_templateFrontmatter(t)}---\n${t.body}');
    final text = (removeField(n, 'schema') as TextOk).text;
    // Criteria in a template are examples (F-9): a new issue starts with none; its real criteria are added after.
    final withoutCriteria = parseNote(t.path, text);
    final drop = {
      for (final c in withoutCriteria.criteria)
        for (var l = c.line; l <= c.endLine; l++) l,
    };
    if (drop.isEmpty) return text;
    final lines = Lines.of(text);
    for (final l in drop.toList()..sort((a, b) => b.compareTo(a))) {
      lines.lines.removeAt(l);
    }
    return lines.text;
  }

  String _templateFrontmatter(IssueTemplate t) {
    final source = ws.notes[t.path]!;
    final lines = source.text.split('\n');
    return '${lines.sublist(1, source.frontmatterEnd!).join('\n')}\n';
  }

  String _triageTemplate(String teamKey) =>
      '''---
id: $teamKey-000
title: ""
type: issue
status: Backlog
priority: 3
labels: []
blocked_by: []
waiting_on: []
created: YYYY-MM-DD
updated: YYYY-MM-DD
---

# $teamKey-000 Title

**Priority:** Medium

## Why

## Acceptance criteria

## Log
- YYYY-MM-DD: created.
''';

  List<String> _orderFor(Project project) {
    final order = <String>[..._standardOrder];
    for (final s in project.template?.properties ?? const <PropertySpec>[]) {
      if (!order.contains(s.key)) order.insert(order.indexOf('estimate'), s.key);
    }
    return order;
  }

  String? _headerFor(Note n, Project? project, String teamKey) {
    final priority = n.integer('priority') ?? 3;
    final m = project?.milestones[n.string('milestone')];
    final parent = n.string('parent');
    final p = parent == null ? null : ws.index.resolveIssue(parent, teamKey);
    return formatHeaderLine(
      milestoneLink: m == null ? null : pathLink(m.note.path, m.title),
      priorityName: _priorityNames[priority.clamp(0, 4)],
      parentLink: p == null ? parent : issueLink(p.id, p.title),
      epic: n.string('type') == 'epic',
    );
  }

  String _authorFor(Team team) {
    final a = actor;
    if (a is Agent) return ' (agent, session ${a.session})';
    return a is Human && a.member != team.lead ? ' (${a.member})' : '';
  }

  /// Records that [i] moves to [to] and rewrites every link that resolved to its old path (not via an alias).
  Problem? _relocate(Issue i, String to) => _relocatePath(i.path, to);

  /// Moves the note at [from] to [to] and rewrites every link to it.
  Problem? _relocatePath(String from, String to) {
    if (to == from) return null;
    if (ws.notes.containsKey(to) && to.toLowerCase() != from.toLowerCase()) {
      return _problem('path-taken', '$to already exists', from);
    }
    _moves[from] = to;
    _rewriteLinksTo({from: to});
    return null;
  }

  /// Rewrites every link to a path in [moved] (old path → new path) to follow it: a link by path gets the new path
  /// (without `.md`), a link by name the new name. Links through an alias are left alone.
  void _rewriteLinksTo(Map<String, String> moved) {
    if (moved.isEmpty) return;
    for (final n in ws.notes.values.where((n) => n.kind != NoteKind.template)) {
      final current = _texts[n.path] ?? n.text;
      final rewritten = rewriteLinks(current, (l) {
        final r = ws.resolver.resolve(l.target);
        if (r is! Resolved || r.viaAlias) return null;
        final to = moved[r.path];
        if (to == null) return null;
        final stem = to.endsWith('.md') ? to.substring(0, to.length - 3) : to;
        if (l.target.contains('/')) return stem;
        final name = stem.split('/').last;
        return name == l.target ? null : name;
      });
      if (rewritten != current) {
        _originals.putIfAbsent(n.path, () => n.text);
        _texts[n.path] = rewritten;
      }
    }
  }

  String _author(Issue i) {
    final a = actor;
    if (a is Agent) return ' (agent, session ${a.session})';
    final lead = ws.team(i.teamKey)?.lead;
    return a is Human && a.member != lead ? ' (${a.member})' : '';
  }

  TextResult _setProperty(Issue i, Note n, String key, Object? value) {
    final team = ws.team(i.teamKey)!;
    switch (key) {
      case 'id' || 'title' || 'created' || 'updated':
        return TextRefused(_problem('not-settable', '$key is changed by its own edit, not SetProperty', i.path));
      case 'status':
        final r = checkStatusChange(ws, i, '$value', actor);
        if (r is Refused) return TextRefused(r.problem);
        var t = setField(n, key, value, order: _order(i));
        if (t is TextOk && i.status == 'In Progress' && value != 'In Progress') {
          t = _release(parseNote(i.path, t.text));
        }
        return t;
      case 'priority':
        if (value is! int || value < 0 || value > 4) {
          return TextRefused(_problem('priority-invalid', 'priority must be 0–4', i.path));
        }
      case 'milestone':
        final project = i.projectId == null ? null : ws.project(i.projectId!);
        if (value != null && (project == null || !project.milestones.containsKey(value))) {
          return TextRefused(
            _problem('milestone-unknown', '$value is not a milestone of ${i.projectId ?? 'Triage'}', i.path),
          );
        }
      case 'parent':
        if (value != null) {
          final p = ws.index.resolveIssue('$value', i.teamKey);
          if (p == null) return TextRefused(_problem('not-found', 'no issue $value in ${team.key}', i.path));
          if (p.type != IssueType.epic) {
            return TextRefused(_problem('parent-not-epic', '${p.id} is not an epic', i.path));
          }
          value = issueLink(p.id, p.title);
        }
      case 'type':
        if (value != 'issue' && value != 'epic') {
          return TextRefused(_problem('type-invalid', 'type must be issue or epic', i.path));
        }
    }
    return setField(n, key, value, order: _order(i));
  }

  TextResult _listOp(Issue i, Note n, String key, String item, {required bool add}) {
    final team = ws.team(i.teamKey)!;
    var value = item;
    if (key == 'blocked_by') {
      final b = ws.index.resolveIssue(item, i.teamKey);
      if (b == null) return TextRefused(_problem('not-found', 'no issue $item in ${team.key}', i.path));
      if (add && b.id == i.id) return TextRefused(_problem('blocked-by-self', 'an issue cannot block itself', i.path));
      value = issueLink(b.id, b.title);
      if (!add) {
        // Remove whichever written form points at it.
        final written = n.list(key).where((raw) => ws.index.resolveIssue(raw, i.teamKey)?.id == b.id).firstOrNull;
        if (written == null) return TextOk(n.text);
        value = written;
      }
    } else if (add && key == 'labels' && !team.labels.contains(item)) {
      return TextRefused(_problem('label-unknown', '"$item" is not one of ${team.key}\'s labels', i.path));
    } else if (add && key == 'waiting_on' && !team.members.contains(item) && !team.agents.contains(item)) {
      return TextRefused(_problem('member-unknown', '"$item" is not a member or agent of ${team.key}', i.path));
    }
    return add ? addListItem(n, key, value, order: _order(i)) : removeListItem(n, key, value);
  }

  TextResult _claim(Issue i, Note n) {
    final by = switch (actor) {
      final Agent a => a.claimId,
      final Human h => h.member,
    };
    if (i.claim != null && i.claim!.by != by && isClaimLive(ws, i, clock.now())) {
      return TextRefused(_problem('rule-claimed', '${i.id} is claimed by ${i.claim!.by}', i.path));
    }
    final t = setField(n, 'claimed_by', by, order: _order(i));
    if (t is TextRefused) return t;
    return setField(parseNote(i.path, (t as TextOk).text), 'claimed_at', clock.isoNow(), order: _order(i));
  }

  TextResult _release(Note n) {
    final t = removeField(n, 'claimed_by');
    return removeField(parseNote(n.path, (t as TextOk).text), 'claimed_at');
  }
}

/// The result of [apply] (TDP §4.2.2): [Applied], [Conflict] or [Rejected].
sealed class ApplyResult {}

/// Written. [workspace] is the workspace after the write.
final class Applied implements ApplyResult {
  /// Creates the result.
  const Applied(this.plan, this.workspace);

  /// The plan that was written (from the last attempt).
  final Plan plan;

  /// The workspace after the write.
  final Workspace workspace;
}

/// Not written: another writer changed [key] of [path] too (PRD FI-3). [mine] is what this edit wanted, [theirs]
/// what is there now.
final class Conflict implements ApplyResult {
  /// Creates the result.
  const Conflict(this.path, this.key, this.mine, this.theirs);

  /// The file.
  final String path;

  /// A frontmatter key, or `criterion N` (1-based).
  final String key;

  /// This edit's value.
  final Object? mine;

  /// The value now on disk.
  final Object? theirs;
}

/// Plans [edit] and writes it (TDP TD-4, §3.2): each change with its base hash. When a file changed since it was
/// read, the touched files are re-read; if the other writer changed something this edit also changes, the result
/// is a [Conflict]; otherwise the edit (not the patch) is planned again, up to [maxRetries] times.
Future<ApplyResult> apply(
  VaultFs fs,
  Workspace ws,
  Edit edit,
  Actor actor, {
  required Clock clock,
  int maxRetries = 3,
}) async {
  for (var attempt = 0; ; attempt++) {
    final planned = edit is RestoreFiles
        ? Planned(Plan(edit.changes, invertChanges(ws, edit.changes)))
        : plan(ws, edit, actor, clock);
    if (planned is Rejected) return planned;
    final p = (planned as Planned).plan;
    var stale = false;
    for (final c in p.changes) {
      final ok = switch (c) {
        Patch(:final path, :final baseHash, :final text) =>
          await fs.writeAtomic(path, text, baseHash: baseHash) is Written,
        Create(:final path, :final text, :final unique, :final within) => await fs.createExclusive(
          path,
          text,
          unique: unique,
          within: within,
        ),
        Move(:final from, :final path) => await _tryMove(fs, from, path),
        Delete(:final path, :final baseHash) => await fs.delete(path, baseHash: baseHash) is Written,
        MakeFolder(:final path) => await fs.makeFolder(path),
        RemoveFolder(:final path) => await fs.removeFolder(path),
        MoveFolder(:final from, :final path) => await fs.moveFolder(from, path),
      };
      if (!ok) {
        stale = true;
        break;
      }
    }
    final fresh = await _refresh(fs, ws, p);
    if (!stale) return Applied(p, fresh);
    final conflict = _conflict(ws, fresh, p);
    if (conflict != null) return conflict;
    if (attempt >= maxRetries || edit is RestoreFiles) {
      return Rejected(
        Problem('contention', 'the file kept changing; tried ${attempt + 1} times', path: p.changes.first.path),
      );
    }
    ws = fresh;
  }
}

Future<bool> _tryMove(VaultFs fs, String from, String to) async {
  try {
    await fs.move(from, to);
    return true;
  } on Object {
    return false;
  }
}

/// [ws] with every path [p] touches re-read from [fs] (and its folders as they now are, when [p] changes folders).
/// Paths F-4 ignores (`.trash/`, where deletes go) are dropped, never read.
Future<Workspace> _refresh(VaultFs fs, Workspace ws, Plan p) async {
  List<String> inside(String folder) => [
    for (final path in [...ws.notes.keys, ...ws.otherPaths])
      if (path.startsWith('$folder/')) path,
  ];
  final paths = <String>{
    for (final c in p.changes)
      ...switch (c) {
        Move(:final from, :final path) => [from, path],
        // A folder's files leave their old paths; the new ones are read (a folder coming back out of the trash
        // has files the workspace never knew: they are listed below).
        MoveFolder(:final from, :final path) => [
          for (final f in inside(from)) ...[f, '$path${f.substring(from.length)}'],
        ],
        MakeFolder() || RemoveFolder() => const <String>[],
        _ => [c.path],
      },
  };
  final folderChanges = p.changes.where((c) => c is MakeFolder || c is RemoveFolder || c is MoveFolder).toList();
  if (folderChanges.isNotEmpty) {
    for (final c in folderChanges.whereType<MoveFolder>()) {
      if (isExcludedPath(c.path)) continue;
      for (final path in await fs.listPaths()) {
        if (path.startsWith('${c.path}/')) paths.add(path);
      }
    }
  }
  // A create that lost its ID to another writer: pick up the files that appeared in its folders since, or the
  // re-plan would choose the same taken ID again.
  final within = {for (final c in p.changes.whereType<Create>()) ...c.within};
  if (within.isNotEmpty) {
    for (final e in await fs.list()) {
      if (!ws.notes.containsKey(e.path) && within.any((d) => e.path.startsWith('$d/'))) paths.add(e.path);
    }
  }
  var out = ws;
  for (final path in paths) {
    out = out.withText(path, isExcludedPath(path) ? null : await fs.read(path));
  }
  if (folderChanges.isNotEmpty) out = out.withFolders((await fs.listFolders()).toSet());
  return out;
}

/// A conflict when another writer changed, between [before] and [now], a frontmatter key or criterion that [p]
/// changes. `updated` never conflicts (every writer stamps it).
Conflict? _conflict(Workspace before, Workspace now, Plan p) {
  for (final c in p.changes.whereType<Patch>()) {
    final old = before.notes[c.path], cur = now.notes[c.path];
    if (old == null || cur == null) continue;
    final mine = parseNote(c.path, c.text);
    for (final key in {...old.fields.keys, ...mine.fields.keys}) {
      if (key == 'updated') continue;
      final wanted = '${mine[key]}', was = '${old[key]}', is_ = '${cur[key]}';
      if (wanted != was && is_ != was && is_ != wanted) return Conflict(c.path, key, mine[key], cur[key]);
    }
    for (var k = 0; k < old.criteria.length && k < mine.criteria.length && k < cur.criteria.length; k++) {
      final w = mine.criteria[k].checked, b = old.criteria[k].checked, n = cur.criteria[k].checked;
      if (w != b && n != b && n != w) return Conflict(c.path, 'criterion ${k + 1}', w, n);
    }
  }
  return null;
}

/// The changes that undo [changes] applied in order to [ws] (the inverse of a [RestoreFiles], so an undo can be
/// redone). Patches and deletes of files [ws] doesn't hold as notes can't be inverted and are left out.
RestoreFiles invertChanges(Workspace ws, List<FileChange> changes) {
  final state = <String, String?>{};
  String? textOf(String path) => state.containsKey(path) ? state[path] : ws.notes[path]?.text;
  final inverse = <FileChange>[];
  for (final c in changes) {
    switch (c) {
      case Patch(:final path, :final text):
        final before = textOf(path);
        if (before != null) inverse.add(Patch(path, hashText(text), before));
        state[path] = text;
      case Create(:final path, :final text):
        inverse.add(Delete(path, hashText(text)));
        state[path] = text;
      case Delete(:final path):
        final before = textOf(path);
        if (before != null) inverse.add(Create(path, before));
        state[path] = null;
      case Move(:final from, :final path):
        inverse.add(Move(path, from));
        state[path] = textOf(from);
        state[from] = null;
      case MakeFolder(:final path):
        inverse.add(RemoveFolder(path));
      case RemoveFolder(:final path):
        inverse.add(MakeFolder(path));
      case MoveFolder(:final from, :final path):
        inverse.add(MoveFolder(path, from));
        _moveFolderState(state, ws, from, path);
    }
  }
  return RestoreFiles(inverse.reversed.toList());
}

/// In [state] (path → text, null for gone, over [ws]'s notes), the files of folder [from] moved to [to].
void _moveFolderState(Map<String, String?> state, Workspace ws, String from, String to) {
  final paths = {...ws.notes.keys, ...state.keys}.where((p) => p.startsWith('$from/')).toList();
  for (final path in paths) {
    final text = state.containsKey(path) ? state[path] : ws.notes[path]?.text;
    if (text == null) continue;
    state['$to${path.substring(from.length)}'] = text;
    state[path] = null;
  }
}

/// Plans an undo (PRD FI-6) against [ws] as it is now. [inverse] is the inverse of what the app wrote and [written]
/// the texts it wrote, by path. A file still exactly as written is restored byte for byte. A file changed since is
/// merged line by line (diff3 of written → restore and written → now): `updated:` and the header line are taken
/// from now and then re-derived, so they never conflict. A change to the same lines is refused, naming what changed.
/// Files that were renamed, created or deleted by the edit must be unchanged.
PlanResult planUndo(Workspace ws, RestoreFiles inverse, Map<String, String> written, Clock clock) {
  final planner = _Planner(ws, const Human('undo'), clock);
  final hasMove = inverse.changes.any((c) => c is Move);
  // Paths as the inverse goes: an undone rename moves the file back before patching it at its old path.
  final state = <String, String?>{};
  String? textOf(String path) => state.containsKey(path) ? state[path] : ws.notes[path]?.text;
  final out = <FileChange>[];
  for (final c in inverse.changes) {
    switch (c) {
      case Patch(:final path, :final baseHash, :final text):
        final now = textOf(path);
        if (now == null) return Rejected(Problem('undo-gone', '$path no longer exists', path: path));
        if (hashText(now) == baseHash) {
          out.add(c);
          state[path] = text;
          continue;
        }
        final w = written[path];
        if (w == null || hasMove) {
          return Rejected(Problem('undo-changed', '$path changed since, so the rename can\'t be undone', path: path));
        }
        final merged = _mergeUndo(path, w, text, now);
        if (merged is Problem) return Rejected(merged);
        var result = merged as String;
        final issue = ws.issues.values.where((i) => i.path == path).firstOrNull;
        if (issue != null) {
          planner._texts[path] = result;
          final problem = planner._onIssue(issue.id, (i, n) => TextOk(n.text), force: true);
          if (problem != null) return Rejected(problem);
          result = planner._texts[path]!;
        }
        out.add(Patch(path, hashText(now), result));
        state[path] = result;
      case Delete(:final path, :final baseHash):
        final now = textOf(path);
        if (now == null) return Rejected(Problem('undo-gone', '$path no longer exists', path: path));
        if (hashText(now) != baseHash) {
          return Rejected(Problem('undo-changed', '$path changed since it was created', path: path));
        }
        out.add(c);
        state[path] = null;
      case Create(:final path, :final text):
        if (textOf(path) != null) return Rejected(Problem('undo-exists', '$path exists again', path: path));
        out.add(c);
        state[path] = text;
      case Move(:final from, :final path):
        // Out of `.trash/` (an undone delete), the workspace never sees the file: the move itself checks it.
        if (!isExcludedPath(from) && textOf(from) == null) {
          return Rejected(Problem('undo-gone', '$from no longer exists', path: from));
        }
        out.add(c);
        state[path] = textOf(from);
        state[from] = null;
      case MakeFolder(:final path):
        if (ws.hasFolder(path)) return Rejected(Problem('undo-exists', '$path exists again', path: path));
        out.add(c);
      case RemoveFolder():
        out.add(c); // refused by the disk if anything was put in it since
      case MoveFolder(:final from, :final path):
        if (!isExcludedPath(from) && !ws.hasFolder(from)) {
          return Rejected(Problem('undo-gone', '$from no longer exists', path: from));
        }
        out.add(c);
        _moveFolderState(state, ws, from, path);
    }
  }
  return Planned(Plan(out, invertChanges(ws, out)));
}

/// [now] with the change from [written] to [restore] taken back, or a [Problem] when [now] changed the same lines.
Object _mergeUndo(String path, String written, String restore, String now) {
  const updated = '\u0000updated', header = '\u0000header';
  List<String> masked(Note n) {
    final lines = n.text.split('\n');
    final u = n.fields['updated'];
    if (u != null) lines[u.startLine] = updated;
    if (n.headerLine != null) lines[n.headerLine!.line] = header;
    return lines;
  }

  final w = parseNote(path, written), r = parseNote(path, restore), n = parseNote(path, now);
  switch (merge3(masked(w), masked(r), masked(n))) {
    case MergeConflict(:final baseLine):
      final field = w.fields.values.where((f) => f.startLine <= baseLine && baseLine <= f.endLine).firstOrNull;
      final crit = w.criteria.indexWhere((c) => c.line <= baseLine && baseLine <= c.endLine);
      final what = field != null
          ? '${field.key} changed since (now ${n[field.key] ?? 'empty'})'
          : crit >= 0
          ? 'criterion ${crit + 1} changed since'
          : 'line ${baseLine + 1} changed since';
      return Problem('undo-conflict', 'can\'t undo: $what', path: path, line: baseLine);
    case Merged(:final lines):
      final nowLines = now.split('\n');
      final u = n.fields['updated'], h = n.headerLine;
      return [
        for (final l in lines)
          l == updated
              ? (u != null ? nowLines[u.startLine] : written.split('\n')[w.fields['updated']!.startLine])
              : l == header
              ? (h != null ? nowLines[h.line] : written.split('\n')[w.headerLine!.line])
              : l,
      ].join('\n');
  }
}

/// The next free issue ID in [teamKey] (F-12): one more than the highest number among the team's issues, their
/// `aliases` with the team's key, and [taken].
String nextIssueId(Workspace ws, String teamKey, {Iterable<String> taken = const []}) {
  final re = RegExp('^$teamKey-(\\d{3,})\$');
  var max = 0;
  for (final id in [
    for (final i in ws.issues.values) ...[i.id, ...i.aliases],
    for (final n in ws.notes.values.where((n) => n.kind == NoteKind.issue)) n.path.split('/').last.split(' ').first,
    for (final path in ws.unparsed.where((p) => kindForPath(p) == NoteKind.issue))
      path.split('/').last.split(' ').first,
    ...taken,
  ]) {
    final m = re.firstMatch(id);
    if (m != null && int.parse(m[1]!) > max) max = int.parse(m[1]!);
  }
  return '$teamKey-${(max + 1).toString().padLeft(3, '0')}';
}
