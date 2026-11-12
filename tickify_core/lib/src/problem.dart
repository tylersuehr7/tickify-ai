import 'edit.dart';

/// How serious a [Problem] is.
enum Severity {
  /// The note can't be read as intended.
  error,

  /// Readable, but not in the canonical form or likely a mistake.
  warning,

  /// Worth knowing; nothing is wrong.
  info,
}

/// Something wrong with a note or the workspace, at a location. Parse problems come from `parseNote`; lint adds the
/// rest (PRD LT-1).
final class Problem {
  /// Creates a problem.
  const Problem(this.code, this.message, {required this.path, this.line, this.severity = Severity.error, this.fix});

  /// Stable kebab-case code, e.g. `yaml-invalid`.
  final String code;

  /// One line, for people.
  final String message;

  /// Workspace-relative path of the note.
  final String path;

  /// 0-based line in the file, when the problem has one.
  final int? line;

  /// How serious it is.
  final Severity severity;

  /// The edit that fixes it, when the rule has exactly one right answer (PRD LT-3).
  final Edit? fix;

  @override
  String toString() => '$path${line == null ? '' : ':${line! + 1}'}: $code: $message';
}
