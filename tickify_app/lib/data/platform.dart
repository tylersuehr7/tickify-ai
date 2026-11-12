/// What the app asks the operating system for: opening things, folder pickers, the clipboard. Each is a function
/// value so tests can replace it.
library;

import 'dart:async';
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

/// The text on the clipboard, if any (replaced in tests).
Future<String?> Function() readClipboardText = () async => (await Clipboard.getData(Clipboard.kTextPlain))?.text;

const _pasteboard = MethodChannel('tickify/pasteboard');

/// An image on the clipboard (a screenshot, a copied picture) as PNG bytes, if there is one (replaced in tests).
/// macOS answers through the `tickify/pasteboard` channel in `MainFlutterWindow.swift`.
Future<Uint8List?> Function() readClipboardImage = () async {
  try {
    return await _pasteboard.invokeMethod<Uint8List>('readImage');
  } on MissingPluginException {
    return null;
  }
};

/// Files dragged from Finder and dropped on the window: their paths, and where (window coordinates, logical pixels).
typedef FileDrop = ({List<String> paths, Offset at});

final _drops = StreamController<FileDrop>.broadcast();
var _listening = false;

/// Every drop of files on the window. macOS sends them through the `tickify/pasteboard` channel.
Stream<FileDrop> get fileDrops {
  if (!_listening) {
    _listening = true;
    _pasteboard.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (call.method == 'drop' && args is Map<Object?, Object?>) {
        final paths = (args['paths'] as List? ?? const []).whereType<String>().toList();
        final at = Offset((args['x'] as num? ?? 0).toDouble(), (args['y'] as num? ?? 0).toDouble());
        if (paths.isNotEmpty) _drops.add((paths: paths, at: at));
      }
      return null;
    });
  }
  return _drops.stream;
}

/// For tests: as if [paths] were dropped on the window at [at].
void debugDropFiles(List<String> paths, Offset at) => _drops.add((paths: paths, at: at));

/// Asks for an image file to insert; its path (replaced in tests).
Future<String?> Function() pickImage = () async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(label: 'Images', extensions: ['png', 'jpg', 'jpeg', 'gif', 'webp', 'heic', 'svg']),
  ],
  confirmButtonText: 'Insert',
))?.path;

/// [path] for reading: the home folder shown as `~`.
String friendlyPath(String path) {
  final home = Platform.environment['HOME'];
  return home != null && (path == home || path.startsWith('$home/')) ? '~${path.substring(home.length)}' : path;
}
