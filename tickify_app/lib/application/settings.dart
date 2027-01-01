import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../common/markdown/prose_style.dart';
import '../easter_eggs/finishes.dart';

/// Which appearance the app uses.
enum AppearanceMode {
  /// Follow the system.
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

/// A background: a tint the frame, canvas and surfaces are made from (for dark and light alike). The first is the
/// default: the theme's own lavender-ink.
final class BackgroundPreset {
  /// Creates a preset; a null [tint] is the theme's own palette.
  const BackgroundPreset(this.id, this.name, this.tint);

  /// Stored in the settings file.
  final String id;

  /// Shown in Settings.
  final String name;

  /// The hue and saturation the palette is made from.
  final Color? tint;
}

/// The backgrounds Settings offers.
const backgroundPresets = [
  BackgroundPreset('lavender', 'Lavender', null),
  BackgroundPreset('neutral', 'Neutral', Color(0xFF808080)),
  BackgroundPreset('slate', 'Slate', Color(0xFF5E7290)),
  BackgroundPreset('ocean', 'Ocean', Color(0xFF2F7FC1)),
  BackgroundPreset('forest', 'Forest', Color(0xFF3A8B66)),
  BackgroundPreset('plum', 'Plum', Color(0xFF9A4F9E)),
  BackgroundPreset('rose', 'Rose', Color(0xFFC0586F)),
  BackgroundPreset('sand', 'Sand', Color(0xFFB08A4E)),
];

/// The app's own preferences (not the workspace's): appearance, accent, background, a finish once found, the
/// editor's text, what the Library and the workspace's Issues show and whether the sidebar is folded, kept in
/// `appearance.json` in the support folder. Changing one notifies, so the app re-themes at once, and saves.
class AppSettings extends ChangeNotifier {
  /// Settings kept in [file]; null keeps them in memory only (tests).
  AppSettings({this.file}) {
    _load();
    _saved = _toJson();
  }

  /// The settings file.
  final String? file;

  var _mode = AppearanceMode.system;
  var _accent = accentPresets.first;
  var _background = backgroundPresets.first;
  var _prose = ProseStyle.standard;
  var _finishesUnlocked = false;
  Finish? _finish;
  var _libraryShowsPods = true;
  var _libraryShowsProjects = false;
  var _issuesShowPods = true;
  var _issuesShowProjects = true;
  var _sidebarCollapsed = false;

  /// Whether the workspace's Issues lists each pod's own issues below those in no pod (Settings › Issues).
  bool get issuesShowPods => _issuesShowPods;

  set issuesShowPods(bool show) {
    if (show == _issuesShowPods) return;
    _issuesShowPods = show;
    _changed();
  }

  /// Whether the workspace's Issues lists each project's issues with its pod's (Settings › Issues).
  bool get issuesShowProjects => _issuesShowProjects;

  set issuesShowProjects(bool show) {
    if (show == _issuesShowProjects) return;
    _issuesShowProjects = show;
    _changed();
  }

  /// Whether the sidebar is folded away (⌘\, or the button beside the window's).
  bool get sidebarCollapsed => _sidebarCollapsed;

  set sidebarCollapsed(bool collapsed) {
    if (collapsed == _sidebarCollapsed) return;
    _sidebarCollapsed = collapsed;
    _changed();
  }

  /// Whether the Library shows each pod's library below the workspace's (Settings › Library).
  bool get libraryShowsPods => _libraryShowsPods;

  set libraryShowsPods(bool show) {
    if (show == _libraryShowsPods) return;
    _libraryShowsPods = show;
    _changed();
  }

  /// Whether the Library shows each project's library under its pod's (Settings › Library).
  bool get libraryShowsProjects => _libraryShowsProjects;

  set libraryShowsProjects(bool show) {
    if (show == _libraryShowsProjects) return;
    _libraryShowsProjects = show;
    _changed();
  }

  /// Whether the finishes have been found (and Settings shows them).
  bool get finishesUnlocked => _finishesUnlocked;

  /// The finish in use, or null for the chosen accent and background.
  Finish? get finish => _finish;

  set finish(Finish? f) {
    if (f?.id == _finish?.id) return;
    _finish = f;
    _changed();
  }

  /// Shows the finishes in Settings from now on.
  void unlockFinishes() {
    if (_finishesUnlocked) return;
    _finishesUnlocked = true;
    _changed();
  }

  /// How notes' text is set (Settings › Editor).
  ProseStyle get prose => _prose;

  set prose(ProseStyle p) {
    if (p == _prose) return;
    _prose = p;
    _changed();
  }

  /// The appearance.
  AppearanceMode get mode => _mode;

  /// The accent.
  AccentPreset get accent => _accent;

  /// The background.
  BackgroundPreset get background => _background;

  /// Picking a background (any, even the one kept under a finish) leaves the finish: it is a whole look.
  set background(BackgroundPreset b) {
    if (b.id == _background.id && _finish == null) return;
    _background = b;
    _finish = null;
    _changed();
  }

  set mode(AppearanceMode m) {
    if (m == _mode) return;
    _mode = m;
    _changed();
  }

  /// Picking an accent leaves the finish too.
  set accent(AccentPreset a) {
    if (a.id == _accent.id && _finish == null) return;
    _accent = a;
    _finish = null;
    _changed();
  }

  /// The preferences as the file has them.
  Map<String, Object?> _toJson() => {
    'appearance': _mode.name,
    'accent': _accent.id,
    'background': _background.id,
    if (_prose != ProseStyle.standard) 'editor': _prose.toJson(),
    if (_finishesUnlocked) 'finishes': true,
    if (_finish != null) 'finish': _finish!.id,
    if (!_libraryShowsPods) 'library_pods': false,
    if (_libraryShowsProjects) 'library_projects': true,
    if (!_issuesShowPods) 'issues_pods': false,
    if (!_issuesShowProjects) 'issues_projects': false,
    if (_sidebarCollapsed) 'sidebar_collapsed': true,
  };

  /// The preferences as they were when last read or saved here: what differs from them now is what changed here.
  late Map<String, Object?> _saved;

  void _changed() {
    notifyListeners();
    final f = file;
    if (f == null) return;
    try {
      // Every window keeps its preferences in this one file. Only what changed here is written, over what the file
      // has now: folding the sidebar in one window does not undo the accent picked in another.
      final mine = _toJson(), file = File(f);
      final onDisk = _read(file); // null when there is none yet, or it is damaged: then all of it is written
      if (onDisk != null) {
        for (final key in {...mine.keys, ..._saved.keys}) {
          if (jsonEncode(mine[key]) == jsonEncode(_saved[key])) continue;
          mine.containsKey(key) ? onDisk[key] = mine[key] : onDisk.remove(key);
        }
      }
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(onDisk ?? mine));
      _saved = mine;
    } on Object {
      // A preference that cannot be saved still applies for this run.
    }
  }

  static Map<String, Object?>? _read(File file) {
    try {
      return jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    } on Object {
      return null;
    }
  }

  void _load() {
    final f = file;
    final j = f == null ? null : _read(File(f));
    if (j == null) return; // no file, or a damaged one: defaults
    try {
      _mode = AppearanceMode.values.asNameMap()[j['appearance']] ?? _mode;
      _accent = accentPresets.where((a) => a.id == j['accent']).firstOrNull ?? _accent;
      _background = backgroundPresets.where((b) => b.id == j['background']).firstOrNull ?? _background;
      _prose = ProseStyle.fromJson(j['editor']);
      _finishesUnlocked = j['finishes'] == true;
      _finish = _finishesUnlocked ? finishes.where((f) => f.id == j['finish']).firstOrNull : null;
      _libraryShowsPods = j['library_pods'] != false;
      _libraryShowsProjects = j['library_projects'] == true;
      _issuesShowPods = j['issues_pods'] != false;
      _issuesShowProjects = j['issues_projects'] != false;
      _sidebarCollapsed = j['sidebar_collapsed'] == true;
    } on Object {
      // A value of the wrong kind: what was read before it stays, the rest are defaults.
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
