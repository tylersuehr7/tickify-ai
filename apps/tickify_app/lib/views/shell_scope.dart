import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../state/prompts.dart';
import 'picker.dart';

/// Lets the main view take keys before the shell (a list takes J/K/Enter while it is shown).
class ShellScope extends InheritedWidget {
  /// Creates the scope.
  const ShellScope({super.key, required this.keys, required super.child});

  /// The main view's key handler, if one registered.
  final ValueNotifier<KeyEventResult Function(LogicalKeyboardKey key)?> keys;

  /// The nearest scope.
  static ShellScope? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellScope>();

  @override
  bool updateShouldNotify(ShellScope old) => old.keys != keys;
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
    required super.child,
  });

  /// Opens the new-issue dialog (for the current view).
  final VoidCallback newIssue;

  /// Opens the new-project dialog, for [team] when given.
  final void Function({String? team}) newProject;

  /// Opens the new-document dialog, in [folder] (a `Resources` folder) when given.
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

  /// The nearest commands, or null outside a shell.
  static ShellCommands? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<ShellCommands>();

  @override
  bool updateShouldNotify(ShellCommands old) => false;
}
