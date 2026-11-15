import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../ai/prompts.dart';
import '../common/picker.dart';

/// Lets the main view take keys before the shell: a list registers its handler here while it is shown, so J/K/Enter
/// move its cursor instead of the sidebar's.
class MainViewKeys extends InheritedWidget {
  /// Creates the scope.
  const MainViewKeys({super.key, required this.handler, required super.child});

  /// The main view's key handler, if one registered.
  final ValueNotifier<KeyEventResult Function(LogicalKeyboardKey key)?> handler;

  /// The nearest scope.
  static MainViewKeys? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MainViewKeys>();

  @override
  bool updateShouldNotify(MainViewKeys old) => old.handler != handler;
}

/// What the shell can open: the dialogs and menus for making things. Pages with a "New …" button ask the shell, so
/// every entry point (sidebar, menu, palette, buttons) leads to the same dialog.
class ShellCommands extends InheritedWidget {
  /// Creates the scope.
  const ShellCommands({
    super.key,
    required this.newIssue,
    required this.newProject,
    required this.newDocument,
    required this.newTeam,
    required this.newMilestone,
    required this.pick,
    this.initWorkspace,
    required this.showPrompt,
    required this.editProperty,
    this.showHistory,
    this.compare,
    this.share,
    this.showMermaidDiagram,
    required super.child,
  });

  /// Opens the Mermaid diagram [code] full screen, to zoom.
  final void Function(String code)? showMermaidDiagram;

  /// Opens the earlier versions of the note at [path].
  final void Function(String path)? showHistory;

  /// Compares two versions of a document (F-40): the one at [older] and the newer one at [newer].
  final void Function(String older, String newer)? compare;

  /// Opens the Share menu (export as PDF or HTML) for the note at [path], below [anchor].
  final void Function(Rect anchor, String path)? share;

  /// Opens the new-issue dialog (for the current view).
  final VoidCallback newIssue;

  /// Opens the new-project dialog, for [team] when given.
  final void Function({String? team}) newProject;

  /// Opens the new-document dialog, in [folder] (a library, a folder in one, or a project's `Resources`) when given.
  final void Function({String? folder}) newDocument;

  /// Opens the new-team dialog.
  final VoidCallback newTeam;

  /// Opens the new-milestone dialog, in [project] when given (else the one on screen).
  final void Function({String? project}) newMilestone;

  /// Opens a picker (a status, a choice, a typed value) over the page.
  final void Function(PickerSpec spec) pick;

  /// Offers to make the open folder a TickifyAI workspace (when it can be one).
  final VoidCallback? initWorkspace;

  /// Shows an AI prompt ([text]) for [title], to copy.
  final void Function(String title, String text, {PromptKind kind}) showPrompt;

  /// Opens property [key]'s picker for [issue] (S, P, L… from the keyboard; a click on the property).
  final void Function(String issue, String key) editProperty;

  /// The nearest commands, or null outside a shell.
  static ShellCommands? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellCommands>();

  @override
  bool updateShouldNotify(ShellCommands old) => false;
}
