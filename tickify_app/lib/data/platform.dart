/// What the app asks the operating system for: opening things, folder pickers, the clipboard. Each is a function
/// value so tests can replace it.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/services.dart';

/// Runs `open` with [args] (replaced in tests, so they don't open a file manager).
Future<void> Function(List<String> args) launcher = (args) => Process.run('open', args);

/// Asks for a folder to open (replaced in tests).
Future<String?> Function() pickFolder = () => getDirectoryPath(confirmButtonText: 'Open');

/// Asks where a new workspace folder goes and what it is called (replaced in tests): its path, not yet created.
Future<String?> Function() pickNewFolder = () async =>
    (await getSaveLocation(suggestedName: 'My Workspace', confirmButtonText: 'Create'))?.path;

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

/// A drawn Mermaid diagram: PNG bytes and their size in logical pixels; or, with [error], why it could not be drawn.
typedef MermaidImage = ({Uint8List? png, double width, double height, String? error});

const _mermaid = MethodChannel('tickify/mermaid');
var _mermaidLoaded = false;

/// How Mermaid draws a diagram: its `base` theme with these [variables] (colors as `#rrggbb`, the font), and extra
/// [css] for the drawing. Made from the app's theme by `mermaidTheme` (mermaid_viewer/mermaid_style.dart).
@immutable
class MermaidTheme {
  /// Creates a theme.
  const MermaidTheme({required this.dark, required this.variables, this.css = ''});

  /// Whether it is for a dark background.
  final bool dark;

  /// Mermaid's `themeVariables`.
  final Map<String, String> variables;

  /// Mermaid's `themeCSS`.
  final String css;

  /// Says which theme this is, for caches.
  String get key => '$dark|$css|${variables.entries.map((e) => '${e.key}=${e.value}').join(';')}';

  @override
  bool operator ==(Object other) => other is MermaidTheme && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Draws Mermaid [code] in [theme], with [scale] times as many pixels as points (more, for zooming in), replaced in
/// tests. macOS draws it with the bundled mermaid.js, through the `tickify/mermaid` channel in
/// `MainFlutterWindow.swift`; the script is handed over on first use.
Future<MermaidImage> Function(String code, {required MermaidTheme theme, double scale}) renderMermaid =
    (code, {required theme, scale = 1}) async {
      try {
        if (!_mermaidLoaded) {
          _mermaidLoaded = true;
          await _mermaid.invokeMethod('load', await rootBundle.loadString('assets/mermaid/mermaid.min.js'));
        }
        final r =
            await _mermaid.invokeMapMethod<String, Object?>('render', {
              'code': code,
              'dark': theme.dark,
              'variables': theme.variables,
              'css': theme.css,
              'scale': scale,
            }) ??
            const {};
        final png = r['png'];
        return (
          png: png is Uint8List ? png : null,
          width: (r['width'] as num? ?? 0).toDouble(),
          height: (r['height'] as num? ?? 0).toDouble(),
          error: r['error'] as String? ?? (png == null ? 'the diagram could not be drawn' : null),
        );
      } on MissingPluginException {
        return (png: null, width: 0.0, height: 0.0, error: 'diagrams can\'t be drawn here');
      }
    };

/// Asks where an exported file goes, suggesting [name]; its path (replaced in tests).
Future<String?> Function(String name, String extension) pickSaveFile = (name, extension) async =>
    (await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [
        XTypeGroup(label: extension.toUpperCase(), extensions: [extension]),
      ],
      confirmButtonText: 'Export',
    ))?.path;

const _export = MethodChannel('tickify/export');

/// Prints the page [html] to a paginated PDF at [path] (replaced in tests). macOS lays it out and prints it through
/// the `tickify/export` channel in `MainFlutterWindow.swift`.
Future<void> Function(String html, String path) printPdf = (html, path) async {
  await _export.invokeMethod('pdf', {'html': html, 'path': path});
};

const _window = MethodChannel('tickify/window');

/// Opens another window of the app (replaced in tests): on [workspace] (a folder) at the page [at] names
/// (`encodeTarget`), or as the app starts when neither is given. macOS makes it through the `tickify/window` channel
/// in `MainFlutterWindow.swift`; each window runs on its own, and they meet in the workspace's files.
Future<void> Function({String? workspace, String? at}) openWindow = ({workspace, at}) async {
  try {
    await _window.invokeMethod('new', {'workspace': ?workspace, 'at': ?at});
  } on MissingPluginException {
    // Not a platform with windows of this kind.
  }
};

/// Closes this window (replaced in tests).
Future<void> Function() closeWindow = () async {
  try {
    await _window.invokeMethod('close');
  } on MissingPluginException {
    // Nothing to close.
  }
};

/// What the menu bar asks of this window: `newTab`, `closeTab`, `newWindow` (File › New Tab…). macOS sends them
/// through the `tickify/window` channel.
Stream<String> get windowCommands {
  if (!_windowListening) {
    _windowListening = true;
    _window.setMethodCallHandler((call) async {
      if (call.method == 'command' && call.arguments is String) _windowCommands.add(call.arguments as String);
      return null;
    });
  }
  return _windowCommands.stream;
}

final _windowCommands = StreamController<String>.broadcast();
var _windowListening = false;

/// For tests: as if the menu bar asked for [command].
void debugWindowCommand(String command) => _windowCommands.add(command);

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
