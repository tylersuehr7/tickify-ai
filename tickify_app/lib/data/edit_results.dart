/// Reading the results of edits.
library;

import 'package:tickify_core/tickify_core.dart';

/// The ID of what [r] created: the first group of [re] in the path of a file it wrote, or '' when it made nothing.
String newIdFrom(ApplyResult r, RegExp re) {
  if (r case Applied(:final plan)) {
    for (final c in plan.changes) {
      final m = re.firstMatch(c.path);
      if (m != null) return m[1]!;
    }
  }
  return '';
}

/// A frontmatter value as shown to a person: lists joined, null as "empty".
String showValue(Object? v) => switch (v) {
  null => 'empty',
  final List<Object?> l => l.isEmpty ? 'empty' : l.join(', '),
  final bool b => b ? 'checked' : 'unchecked',
  _ => '$v',
};

/// A short description of [edit] for notices and the undo menu ("status of ORB-007 → In Review").
String describeEdit(Edit edit) => switch (edit) {
  SetProperty(:final issue, :final key, :final value) =>
    '$key of $issue → ${value is List ? value.join(', ') : value ?? 'empty'}',
  AddToList(:final issue, :final key, :final item) => '$item added to $key of $issue',
  RemoveFromList(:final issue, :final key, :final item) => '$item removed from $key of $issue',
  SetTitle(:final issue, :final title) => '$issue renamed to $title',
  ToggleCriterion(:final issue, :final index, :final checked) =>
    '${checked ? 'Checked' : 'Unchecked'} criterion ${index + 1} of $issue',
  AddCriterion(:final issue) => 'Criterion added to $issue',
  WriteAgentGuide() => 'AGENTS.md written: the guide for agents',
  RetireExitCriteria(:final issue) => 'Exit criteria removed from $issue',
  AppendLog(:final issue) => 'Log line added to $issue',
  CreateIssue(:final pod, :final title) => pod == noPodKey ? 'Created "$title"' : 'Created "$title" in $pod',
  CreatePod(:final name) => 'Created pod $name',
  CreateProject(:final title) => 'Created project $title',
  CreateDocument(:final title) => 'Created document $title',
  WriteBody(:final path) => 'Edited ${path.split('/').last}',
  SetProjectProperty(:final project, key: 'labels') => 'Updated the labels of $project',
  SetProjectProperty(:final project, key: 'title', :final value) => '$project renamed to $value',
  SetProjectProperty(:final project, :final key, :final value) =>
    '${key == 'target_date' ? 'Target date' : 'Status'} of $project → ${value ?? 'none'}',
  SetMilestoneProperty(:final project, :final milestone, :final key, :final value) =>
    '${key == 'target_date' ? 'Target date' : 'Status'} of $milestone ($project) → ${value ?? 'none'}',
  CreateMilestone(:final name) => 'Created milestone $name',
  RenameMilestone(:final milestone, :final name) => '$milestone renamed to $name',
  SetPodList(:final pod, key: 'document_final_statuses') => 'Updated the final document statuses of $pod',
  SetPodList(:final pod, :final key) => 'Updated the ${key.endsWith('statuses') ? 'statuses' : 'labels'} of $pod',
  InitWorkspace() => 'This folder is now a TickifyAI workspace',
  CreateTemplate(:final kind, :final name) =>
    kind == 'project' ? 'Project template customized' : 'Created template $name',
  DeleteTemplate(:final path) => 'Removed template ${path.split('/').last.replaceAll('.md', '')}',
  RenameTemplate(:final name) => 'Template renamed to $name',
  CreateFolder(:final name) => 'Created folder $name',
  RenameDocument(:final path, :final name) => '${_stem(path)} renamed to $name',
  DeleteDocument(:final path) => 'Moved ${_stem(path)} to the trash',
  SetDocumentStatus(:final path, :final status) => 'Status of ${_stem(path)} → $status',
  NewDocumentVersion(:final path, :final major) => 'New ${major ? 'major' : 'minor'} version of ${_stem(path)}',
  RenameFolder(:final path, :final name) => '${path.split('/').last} renamed to $name',
  DeleteFolder(:final path) => 'Moved ${path.split('/').last} to the trash',
  MoveToFolder(:final path, :final folder) =>
    'Moved ${_stem(path)} to ${isLibraryRoot(folder) ? (folder == libraryFolder ? 'the Library' : '${folder.split('/')[folder.split('/').length - 2]}\'s Library') : folder.split('/').last}',
  MoveIssue(:final issue) => '$issue moved',
  ClaimIssue(:final issue) => '$issue claimed',
  ReleaseIssue(:final issue) => '$issue released',
  Batch(:final edits) => '${edits.length} changes',
  _ => 'Edit',
};

/// What to say once [edit] is written as [plan]: [describeEdit], with what only the plan knows: the ID a new issue
/// got, and the one an issue has after a move to another pod ("ORB-008 moved: now HAR-011").
String describeApplied(Edit edit, Plan plan) {
  switch (edit) {
    case CreateIssue(:final title):
      final created = plan.changes.whereType<Create>().firstOrNull;
      if (created != null) return 'Created ${idOfPath(created.path)} $title';
    case MoveIssue():
      for (final m in plan.changes.whereType<Move>()) {
        final was = idOfPath(m.from), now = idOfPath(m.path);
        if (was != now) return '$was moved: now $now';
      }
    default:
  }
  return describeEdit(edit);
}

/// The notes [edit] is about that stay at their paths: on such a note's own page, ⌘Z may take it back (a status, a
/// new version). Empty for everything else.
Set<String> editSubjects(Edit edit) => switch (edit) {
  SetDocumentStatus(:final path) || NewDocumentVersion(:final path) => {path},
  _ => const {},
};

/// A file's name without its folder or `.md`.
String _stem(String path) => path.split('/').last.replaceFirst(RegExp(r'\.md$'), '');
