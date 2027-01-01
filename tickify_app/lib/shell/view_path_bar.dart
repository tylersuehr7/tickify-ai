import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import 'nav.dart';
import 'navigation_rules.dart';

/// The path bar of the folder or file at [path] (workspace-relative; `''` is the workspace's folder): each step by
/// its name on disk (IDs), the steps that are views go there, and the button after them copies the full path. Every
/// view ends with one; a page that edits its file adds its save [state] and [actions].
class ViewPathBar extends StatelessWidget {
  /// Creates the bar.
  const ViewPathBar({
    super.key,
    required this.repository,
    required this.nav,
    required this.path,
    this.state,
    this.actions = const [],
    this.view,
    this.targets = const {},
  });

  /// One more step after the path: the view itself, when it is not a folder (a pod's Issues).
  final String? view;

  /// Where a folder of the path leads, when the page knows better than the folder says (by its path).
  final Map<String, NavTarget> targets;

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  /// The save state, where the page edits the file.
  final SaveState? state;

  /// Small actions at the right end.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => PathBar(
    path: path,
    state: state,
    actions: actions,
    crumbs: [
      for (final s in pathSteps(
        repository.workspace,
        path,
        workspaceName: p.basename(repository.root ?? ''),
        view: view,
        targets: targets,
      ))
        (label: s.label, onTap: s.target == null ? null : () => nav.go(s.target!)),
    ],
    onCopyPath: () => repository.copyPath(path),
  );
}
