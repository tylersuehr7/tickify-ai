import 'dart:io';

import 'package:path/path.dart' as p;

/// The app's version and build number from its bundle's `Info.plist` (`CFBundleShortVersionString`,
/// `CFBundleVersion`, which `flutter build` fills from pubspec's `version:`), or null when not running from a bundle
/// (tests, `flutter run` of a bare executable).
({String version, String build})? appVersion([String? executable]) {
  try {
    final exe = executable ?? Platform.resolvedExecutable;
    final plist = File(p.join(p.dirname(p.dirname(exe)), 'Info.plist'));
    if (!plist.existsSync()) return null;
    final text = plist.readAsStringSync();
    String? value(String key) =>
        RegExp('<key>$key</key>\\s*<string>([^<]*)</string>').firstMatch(text)?.group(1)?.trim();
    final version = value('CFBundleShortVersionString'), build = value('CFBundleVersion');
    if (version == null) return null;
    return (version: version, build: build ?? '');
  } on Object {
    return null;
  }
}
