import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// The folders opened before, kept in `prefs.json`: the last one (reopened at launch) and the recent real workspaces
/// (the Start view lists them). A folder that was opened but never made a workspace is remembered as the last one
/// only, so it is not offered as a workspace.
class RecentWorkspaces extends ChangeNotifier {
  /// Creates the store at [prefsPath].
  RecentWorkspaces(this.prefsPath);

  /// The JSON file.
  final String prefsPath;

  /// How many recent workspaces are kept.
  static const limit = 6;

  Map<String, Object?> _read() {
    try {
      return jsonDecode(File(prefsPath).readAsStringSync()) as Map<String, Object?>;
    } on Object {
      return {};
    }
  }

  void _write(Map<String, Object?> prefs) {
    File(prefsPath).parent.createSync(recursive: true);
    File(prefsPath).writeAsStringSync(jsonEncode(prefs));
  }

  List<String> _recent(Map<String, Object?> prefs) =>
      (prefs['recent'] as List?)?.whereType<String>().toList() ?? const [];

  /// The folder opened last time, if it still exists.
  String? last() {
    final r = _read()['lastWorkspace'] as String?;
    return r != null && Directory(r).existsSync() ? r : null;
  }

  /// The recent workspaces, latest first, that still exist.
  List<String> roots() => [
    for (final r in _recent(_read()))
      if (Directory(r).existsSync()) r,
  ];

  /// Remembers [root] as the last folder, and as the latest recent one when it [isWorkspace].
  void remember(String root, {required bool isWorkspace}) {
    final prefs = _read();
    final recent = [
      if (isWorkspace) root,
      for (final r in _recent(prefs))
        if (r != root || !isWorkspace) r,
    ].take(limit).toList();
    _write({...prefs, 'lastWorkspace': root, 'recent': recent});
    notifyListeners();
  }

  /// Forgets the last folder, so the next launch shows the Start view. The recent workspaces stay.
  void clearLast() {
    _write(_read()..remove('lastWorkspace'));
    notifyListeners();
  }

  /// Drops [root] from the recent workspaces.
  void forget(String root) {
    final prefs = _read();
    _write({
      ...prefs,
      'recent': [
        for (final r in _recent(prefs))
          if (r != root) r,
      ],
    });
    notifyListeners();
  }
}
