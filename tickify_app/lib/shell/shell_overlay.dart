import 'dart:ui';

import '../common/picker.dart';
import 'new_menu.dart';
import 'palette.dart';

/// What is open over the shell: one thing at a time.
sealed class ShellOverlay {
  const ShellOverlay();
}

/// The command palette or the search (⌘K, /, ⌘F).
final class PaletteOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PaletteOverlay(this.mode, {this.query = ''});

  /// Commands or search.
  final PaletteMode mode;

  /// What the input starts with ("New " from ⌘N).
  final String query;
}

/// A property picker over the page (PRD ED-1).
final class PickerOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PickerOverlay(this.spec);

  /// What it picks.
  final PickerSpec spec;
}

/// The new-issue dialog (C, PRD UX-7), in [pod] when it came from a pod's "+".
final class CreateIssueOverlay extends ShellOverlay {
  /// Creates the overlay.
  const CreateIssueOverlay({this.pod});

  /// The pod it starts in, if any.
  final String? pod;
}

/// The pod, project, document or milestone dialog, with where it starts.
final class NewThingOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewThingOverlay(this.kind, {this.pod, this.folder, this.project});

  /// What is being made.
  final NewKind kind;

  /// The pod a project starts in.
  final String? pod;

  /// The folder a document starts in: a library or a folder in one.
  final String? folder;

  /// The project a milestone belongs to.
  final String? project;
}

/// The move dialog for [issue] (PRD FI-4).
final class MoveIssueOverlay extends ShellOverlay {
  /// Creates the overlay.
  const MoveIssueOverlay(this.issue);

  /// The issue being moved.
  final String issue;
}

/// A pod's "+" menu, hanging from [anchor].
final class NewMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const NewMenuOverlay(this.anchor, this.pod);

  /// Where it hangs.
  final Rect anchor;

  /// The pod it is scoped to.
  final String pod;
}

/// The workspace menu, hanging from [anchor] (the sidebar's workspace name).
final class WorkspaceMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const WorkspaceMenuOverlay(this.anchor);

  /// Where it hangs.
  final Rect anchor;
}

/// The earlier versions of the note at [path].
final class HistoryOverlay extends ShellOverlay {
  /// Creates the overlay.
  const HistoryOverlay(this.path);

  /// The note.
  final String path;
}

/// What a document's version changed since the one it supersedes ([older] → [newer], F-35).
final class CompareOverlay extends ShellOverlay {
  /// Creates the overlay.
  const CompareOverlay(this.older, this.newer);

  /// The version before, and the newer one.
  final String older, newer;
}

/// A Mermaid diagram full screen.
final class MermaidDiagramOverlay extends ShellOverlay {
  /// Creates the overlay.
  const MermaidDiagramOverlay(this.code);

  /// The diagram's source.
  final String code;
}

/// The Share menu (export as PDF or HTML) for the note at [path], hanging from [anchor].
final class ShareMenuOverlay extends ShellOverlay {
  /// Creates the overlay.
  const ShareMenuOverlay(this.anchor, this.path);

  /// Where it hangs.
  final Rect anchor;

  /// The note.
  final String path;
}

/// The keyboard shortcuts sheet (?).
final class ShortcutsOverlay extends ShellOverlay {
  /// Creates the overlay.
  const ShortcutsOverlay();
}

/// The make-this-folder-a-workspace dialog.
final class InitWorkspaceOverlay extends ShellOverlay {
  /// Creates the overlay.
  const InitWorkspaceOverlay();
}

/// An AI prompt to read and copy.
final class PromptOverlay extends ShellOverlay {
  /// Creates the overlay.
  const PromptOverlay(this.title, this.text);

  /// What it is for.
  final String title;

  /// The prompt.
  final String text;
}
