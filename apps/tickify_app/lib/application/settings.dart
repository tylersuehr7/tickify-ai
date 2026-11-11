import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

/// Which appearance the app uses.
enum AppearanceMode {
  /// Follow macOS.
  system('System'),

  /// Always light.
  light('Light'),

  /// Always dark.
  dark('Dark');

  const AppearanceMode(this.label);

  /// The name shown in Settings.
  final String label;
}

/// An accent color, tuned for each appearance (lighter on dark, deeper on light, for contrast).
final class AccentPreset {
  /// Creates a preset.
  const AccentPreset(this.id, this.name, this.dark, this.light);

  /// Stored in the settings file.
  final String id;

  /// Shown in Settings.
  final String name;

  /// On the dark appearance.
  final Color dark;

  /// On the light appearance.
  final Color light;

  /// The color for [brightness].
  Color on(Brightness brightness) => brightness == Brightness.dark ? dark : light;
}

/// The accents Settings offers; the first is the default (the theme's own violet).
const accentPresets = [
  AccentPreset('violet', 'Violet', Color(0xFF8B7DFF), Color(0xFF5B4BE0)),
  AccentPreset('blue', 'Blue', Color(0xFF5B9DFF), Color(0xFF2563EB)),
  AccentPreset('teal', 'Teal', Color(0xFF3CC4C4), Color(0xFF0E8A8A)),
  AccentPreset('green', 'Green', Color(0xFF4FC985), Color(0xFF178A4C)),
  AccentPreset('amber', 'Amber', Color(0xFFF2B13C), Color(0xFFB7740A)),
  AccentPreset('orange', 'Orange', Color(0xFFFF8A4C), Color(0xFFD4520F)),
  AccentPreset('rose', 'Rose', Color(0xFFFF6B8B), Color(0xFFD12D57)),
  AccentPreset('graphite', 'Graphite', Color(0xFFB4B8C4), Color(0xFF4A4F5C)),
];

/// The app's own preferences (not the workspace's): appearance and accent, kept in `appearance.json` in the support
/// folder. Changing one notifies, so the app re-themes at once, and saves.
class AppSettings extends ChangeNotifier {
  /// Settings kept in [file]; null keeps them in memory only (tests).
  AppSettings({this.file}) {
    _load();
  }

  /// The settings file.
  final String? file;

  var _mode = AppearanceMode.system;
  var _accent = accentPresets.first;

  /// The appearance.
  AppearanceMode get mode => _mode;

  /// The accent.
  AccentPreset get accent => _accent;

  set mode(AppearanceMode m) {
    if (m == _mode) return;
    _mode = m;
    _changed();
  }

  set accent(AccentPreset a) {
    if (a.id == _accent.id) return;
    _accent = a;
    _changed();
  }

  void _changed() {
    notifyListeners();
    final f = file;
    if (f == null) return;
    try {
      File(f)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'appearance': _mode.name, 'accent': _accent.id}));
    } on Object {
      // A preference that cannot be saved still applies for this run.
    }
  }

  void _load() {
    final f = file;
    if (f == null || !File(f).existsSync()) return;
    try {
      final j = jsonDecode(File(f).readAsStringSync()) as Map<String, Object?>;
      _mode = AppearanceMode.values.asNameMap()[j['appearance']] ?? _mode;
      _accent = accentPresets.where((a) => a.id == j['accent']).firstOrNull ?? _accent;
    } on Object {
      // A damaged file means defaults.
    }
  }
}

/// Provides [AppSettings] to the tree (Settings reads and changes it).
class AppSettingsScope extends InheritedNotifier<AppSettings> {
  /// Creates the scope.
  const AppSettingsScope({super.key, required AppSettings settings, required super.child}) : super(notifier: settings);

  /// The nearest settings, or null.
  static AppSettings? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSettingsScope>()?.notifier;
}
