/// What the app asks the operating system for: opening things, folder pickers, the clipboard. Each is a function
/// value so tests can replace it.
library;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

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
Future<void> showInFolder(String absPath) => launcher(['-R', absPath]);

/// Puts [text] on the clipboard (replaced in tests).
Future<void> Function(String text) copyText = (text) => Clipboard.setData(ClipboardData(text: text));

/// [path] for reading: the home folder shown as `~`.
String friendlyPath(String path) {
  final home = Platform.environment['HOME'];
  return home != null && (path == home || path.startsWith('$home/')) ? '~${path.substring(home.length)}' : path;
}
