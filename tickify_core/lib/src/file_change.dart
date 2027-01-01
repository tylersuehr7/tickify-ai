/// One file change in a plan (`Plan.changes`): what `apply` writes, one at a time.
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

  /// A filename prefix that must be free in [within], e.g. `ORB-021.`: the new issue's ID.
  final String? unique;

  /// Folders searched for [unique]: the pod's `Issues/` and every project's.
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

/// Moves [from] to [path]. With [unique], only if the ID the move gives the issue is still free (a move to another
/// pod, F-12).
final class Move extends FileChange {
  /// Creates the change.
  const Move(this.from, this.path, {this.unique, this.within = const []});

  /// The current path.
  final String from;

  /// A filename prefix that must be free in [within], e.g. `HAR-011.`: the issue's new ID, as for a [Create].
  final String? unique;

  /// Folders searched for [unique]: the new pod's `Issues/` and every one of its projects'.
  final List<String> within;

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
