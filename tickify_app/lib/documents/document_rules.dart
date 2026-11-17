/// Rules about documents.
library;

import 'package:tickify_core/tickify_core.dart';

import '../shell/nav.dart';

/// The folder a new document goes to by default from [at]: the Library shown (or the library folder of the document
/// shown), the project's Library, else the team's.
String? defaultDocumentFolder(Workspace ws, NavTarget at) {
  Team? team;
  switch (at) {
    case LibraryTarget(team: null):
      return libraryFolder;
    case LibraryTarget(team: final k?):
      team = ws.team(k);
    case DocTarget(:final path) when isLibraryPath(path):
      return path.substring(0, path.lastIndexOf('/'));
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      if (p != null) return projectLibrary(p);
    case DocTarget(:final path) when path.contains('/Resources/'):
      // One still in an old Resources/: its project's Library, else its team's.
      final p = ws.projects.values.where((p) => path.startsWith('${p.folder}/Resources/')).firstOrNull;
      if (p != null) return projectLibrary(p);
      team = ws.teams.values.where((t) => path.startsWith('${t.folder}/')).firstOrNull;
    case TeamProjectsTarget(team: final k) || TriageTarget(team: final k) || TeamIssuesTarget(team: final k):
      team = ws.team(k);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      final p = i?.projectId == null ? null : ws.project(i!.projectId!);
      if (p != null) return projectLibrary(p);
      team = i == null ? null : ws.team(i.teamKey);
    default:
  }
  team ??= ws.teams.values.firstOrNull;
  return team == null ? libraryFolder : teamLibrary(team);
}

/// The [StatusIcon] glyph (an issue status) that stands for a document status (F-39): a Draft is open, Approved done,
/// Rejected canceled; a team's own statuses keep their name (In Review has its own; others get the accent ring).
String documentGlyphFor(String status) => switch (status) {
  'Draft' => 'Todo',
  'Approved' => 'Done',
  'Rejected' => 'Canceled',
  _ => status,
};
