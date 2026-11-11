import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Runs `open` with [args] (replaced in tests, so they don't launch Obsidian or a file manager).
Future<void> Function(List<String> args) launcher = (args) => Process.run('open', args);

/// Asks for a folder to open (replaced in tests).
Future<String?> Function() pickFolder = () => getDirectoryPath(confirmButtonText: 'Open');

/// Asks where a new workspace folder goes and what it is called (replaced in tests): its path, not yet created.
Future<String?> Function() pickNewFolder = () async =>
    (await getSaveLocation(suggestedName: 'My Workspace', confirmButtonText: 'Create'))?.path;

/// Opens [absPath] in Obsidian (PRD ED-5): `obsidian://open?path=…` finds the vault that holds the file.
Future<void> openInObsidian(String absPath) => launcher(['obsidian://open?path=${Uri.encodeComponent(absPath)}']);

/// Shows [absPath] selected in its folder.
Future<void> revealInFinder(String absPath) => launcher(['-R', absPath]);

/// Puts [text] on the clipboard.
Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));

/// The result of [installCli].
sealed class InstallResult {
  const InstallResult(this.link);

  /// Where `tickify` goes on the PATH.
  final String link;
}

/// The link was made.
final class Installed extends InstallResult {
  /// Creates the result.
  const Installed(super.link, {required this.onPath});

  /// Whether the folder is on the PATH this app was started with.
  final bool onPath;
}

/// The link already points at this app's `tickify`.
final class AlreadyInstalled extends InstallResult {
  /// Creates the result.
  const AlreadyInstalled(super.link);
}

/// Something else is there (another build, a copy); it was left alone.
final class Occupied extends InstallResult {
  /// Creates the result.
  const Occupied(super.link, this.existing);

  /// What it points to, or the file itself.
  final String existing;
}

/// This build of the app has no bundled `tickify`.
final class NotBundled extends InstallResult {
  /// Creates the result.
  const NotBundled(super.link);
}

/// The `tickify` bundled in the app (`Contents/Resources/tickify`, copied there at build time), or null.
String? bundledCli([String? executable]) {
  final exe = executable ?? Platform.resolvedExecutable;
  final cli = p.join(p.dirname(p.dirname(exe)), 'Resources', 'tickify');
  return File(cli).existsSync() ? cli : null;
}

/// "Install Command Line Tool" (TDP §6): links [bundled] as `tickify` in [binDir] (default `~/.local/bin`). An
/// existing `tickify` that isn't this app's is never replaced; the result says what is there instead.
InstallResult installCli({required String? bundled, String? binDir, Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  final dir = binDir ?? p.join(e['HOME']!, '.local', 'bin');
  final link = p.join(dir, 'tickify');
  if (bundled == null) return NotBundled(link);
  final l = Link(link);
  if (l.existsSync()) {
    final target = l.targetSync();
    if (p.normalize(target) == p.normalize(bundled)) return AlreadyInstalled(link);
    return Occupied(link, target);
  }
  if (File(link).existsSync()) return Occupied(link, link);
  Directory(dir).createSync(recursive: true);
  l.createSync(bundled);
  final onPath = (e['PATH'] ?? '').split(':').map(p.normalize).contains(p.normalize(dir));
  return Installed(link, onPath: onPath);
}

/// What to tell after [installCli].
String describeInstall(InstallResult r) => switch (r) {
  Installed(:final link, onPath: true) => 'Installed: $link. Try `tickify version` in a new terminal.',
  Installed(:final link, onPath: false) =>
    'Installed: $link. Add ${p.dirname(link)} to your PATH (e.g. in ~/.zshrc) to use `tickify`.',
  AlreadyInstalled(:final link) => 'Already installed: $link points to this app.',
  Occupied(:final link, :final existing) =>
    '$link already exists${existing == link ? '' : ' (→ $existing)'}; it was left alone. Remove it to use this app\'s tickify.',
  NotBundled() => 'This build has no bundled tickify (build the app with `flutter build`).',
};
