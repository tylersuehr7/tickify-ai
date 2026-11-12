/// Rules about documents.
library;

import 'package:tickify_core/tickify_core.dart';

import '../shell/nav.dart';

/// The `Resources` folder a new document goes to by default from [at]: the project's, else the team's.
String? defaultDocumentFolder(Workspace ws, NavTarget at) {
  Team? team;
  switch (at) {
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      if (p != null) return '${p.folder}/Resources';
    case TeamProjectsTarget(team: final k) ||
        TeamResourcesTarget(team: final k) ||
        TriageTarget(team: final k) ||
        TeamIssuesTarget(team: final k):
      team = ws.team(k);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      final p = i?.projectId == null ? null : ws.project(i!.projectId!);
      if (p != null) return '${p.folder}/Resources';
      team = i == null ? null : ws.team(i.teamKey);
    default:
  }
  team ??= ws.teams.values.firstOrNull;
  return team == null ? null : '${team.folder}/Resources';
}

/// Whether [body] has nothing but (at most) a heading: a document just created.
bool isBlankBody(String body) {
  final t = body.trim();
  return t.isEmpty || RegExp(r'^#[^\n]*$').hasMatch(t);
}
