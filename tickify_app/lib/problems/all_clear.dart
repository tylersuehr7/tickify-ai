import 'package:flutter/widgets.dart';

import '../common/widgets/empty_scene.dart';

/// The Problems page with nothing to fix: the all-clear scene (a glowing badge with a check), a title, a line and how
/// many files were checked.
class AllClear extends StatelessWidget {
  /// Creates the empty state; [files] is how many files were checked.
  const AllClear({super.key, required this.files});

  /// Files linted.
  final int files;

  @override
  Widget build(BuildContext context) => EmptyScene(
    key: const ValueKey('all-clear'),
    kind: SceneKind.allClear,
    title: 'All clear',
    message: 'Every note follows the format. If something drifts, an edit in Obsidian or an agent\'s write, it shows up here.',
    footer: ScenePill('$files ${files == 1 ? 'file' : 'files'} checked'),
  );
}
