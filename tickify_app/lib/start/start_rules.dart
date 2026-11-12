/// When the app starts on the Start view.
library;

import '../data/workspace_repository.dart';

/// Whether the app shows the Start view: no folder is open, or the open one isn't a workspace yet. (A workspace from
/// a newer TickifyAI is a workspace: it opens in the shell, read-only.)
bool showsStart(WorkspaceRepository c) {
  final ws = c.workspace;
  return ws == null || (!ws.info.writable && ws.info.canInitialize);
}
