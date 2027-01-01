// What the repository has to tell after an edit: a notice to show, or a conflict to settle.
import 'package:tickify_core/tickify_core.dart';

/// A [Conflict] and the edit that ran into it.
class PendingConflict {
  /// Creates the pending conflict.
  const PendingConflict(this.conflict, this.edit);

  /// Which key, both values.
  final Conflict conflict;

  /// What I asked for (re-applied on Keep mine).
  final Edit edit;
}

/// Something to tell after an edit.
class Notice {
  /// Creates a notice.
  const Notice(this.text, {this.error = false});

  /// What happened.
  final String text;

  /// Whether it is a refusal or failure.
  final bool error;
}
