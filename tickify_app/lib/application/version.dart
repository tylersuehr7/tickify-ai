import 'package:flutter/services.dart';

/// The app's version and build number, from `version:` in its `pubspec.yaml` (bundled as an asset, so this works the
/// same on every platform), e.g. `1.2.3+42` → (version: `1.2.3`, build: `42`). Null when the line is missing.
({String version, String build})? parsePubspecVersion(String pubspec) {
  final m = RegExp(r'''^version:\s*["']?([^\s+"']+)(?:\+([^\s"']+))?''', multiLine: true).firstMatch(pubspec);
  if (m == null) return null;
  return (version: m[1]!, build: m[2] ?? '');
}

({String version, String build})? _loaded;
var _read = false;

/// [parsePubspecVersion] of the bundled `pubspec.yaml`, once read (null before, or when it cannot be read).
({String version, String build})? get appVersionNow => _loaded;

/// Reads [appVersion] from the bundled `pubspec.yaml` (once).
Future<({String version, String build})?> appVersion([AssetBundle? bundle]) async {
  if (_read) return _loaded;
  try {
    _loaded = parsePubspecVersion(await (bundle ?? rootBundle).loadString('pubspec.yaml'));
    _read = true;
  } on Object {
    _loaded = null;
  }
  return _loaded;
}
