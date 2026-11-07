import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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
