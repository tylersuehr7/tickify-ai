import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// What the Start view does: open a folder, make a new workspace, reopen or forget a recent one, show Settings.
/// The view draws from here and from the repository; this holds what is only the Start view's (the error shown,
/// whether Settings is open).
class StartViewModel extends ChangeNotifier {
  /// Creates the model; [onCreated] runs once a new workspace is made (the shell asks for its first team).
  StartViewModel({required this.repository, required this.nav, required this.onCreated});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// Called when a workspace was just created.
  final VoidCallback onCreated;

  /// Whether Settings is shown in place of the welcome.
  bool settingsOpen = false;

  /// Why the last open or create failed, if it did.
  String? error;

  /// Whether a folder is being opened (the buttons wait).
  bool get busy => repository.loading;

  /// The open folder's name when it isn't a workspace yet (the banner offers to make it one); null otherwise.
  String? get folderToConvert {
    final ws = repository.workspace;
    return ws != null && ws.info.canInitialize ? p.basename(repository.root ?? '') : null;
  }

  /// The recent workspaces to list: not the folder that is open unless it is a real workspace.
  List<String> get recent => [
    for (final r in repository.recents.roots())
      if (r != repository.root || (repository.workspace?.info.writable ?? false)) r,
  ];

  /// Shows or hides Settings.
  void showSettings(bool open) {
    if (settingsOpen == open) return;
    settingsOpen = open;
    notifyListeners();
  }

  /// Drops [root] from the recent workspaces.
  void forget(String root) => repository.recents.forget(root);

  /// Opens [folder]. Once it is a workspace the shell takes over, so nothing here depends on the view staying.
  Future<void> open(String folder) async {
    _setError(null);
    await repository.open(folder);
    nav.go(const WorkspaceTarget());
    if (repository.error != null) _setError('Could not open ${p.basename(folder)}: ${repository.error}');
  }

  /// Asks for a folder and opens it.
  Future<void> pickAndOpen() async {
    final dir = await pickFolder();
    if (dir != null) await open(dir);
  }

  /// Asks where a new workspace goes, makes it, and moves on to its first team.
  Future<void> pickAndCreate() async {
    final dir = await pickNewFolder();
    if (dir == null) return;
    _setError(null);
    final problem = await repository.createWorkspace(dir);
    if (problem != null) return _setError(problem);
    nav.go(const WorkspaceTarget());
    repository.notice.value = Notice('${p.basename(dir)} is ready. Make its first team.');
    onCreated();
  }

  /// The view's few keys: ⌘O open, ⌘N create, ⌘, Settings, Esc back from Settings.
  KeyEventResult onKey(LogicalKeyboardKey key, {required bool meta}) {
    if (settingsOpen && key == LogicalKeyboardKey.escape) {
      showSettings(false);
    } else if (meta && key == LogicalKeyboardKey.comma) {
      showSettings(true);
    } else if (meta && key == LogicalKeyboardKey.keyO && !settingsOpen) {
      unawaited(pickAndOpen());
    } else if (meta && key == LogicalKeyboardKey.keyN && !settingsOpen) {
      unawaited(pickAndCreate());
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _setError(String? e) {
    error = e;
    notifyListeners();
  }
}
