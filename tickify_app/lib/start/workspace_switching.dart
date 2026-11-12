/// Opening and creating workspaces, the same from the Start view and from the sidebar's workspace menu.
library;

import 'package:path/path.dart' as p;

import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// Opens [folder] and starts over at its Home. Returns why it could not be opened, or null. On failure the workspace
/// that was open stays open, where it was.
Future<String?> openWorkspace(WorkspaceRepository repository, Nav nav, String folder) async {
  await repository.open(folder);
  if (repository.error != null) return 'Could not open ${p.basename(folder)}: ${repository.error}';
  nav.reset();
  return null;
}

/// Makes a new workspace in [folder], opens it at its Home and says it needs a first team. Returns why it could not
/// be made, or null.
Future<String?> createWorkspace(WorkspaceRepository repository, Nav nav, String folder) async {
  final problem = await repository.createWorkspace(folder);
  if (problem != null) return problem;
  nav.reset();
  repository.notice.value = Notice('${p.basename(folder)} is ready. Make its first team.');
  return null;
}
