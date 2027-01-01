// A tool, not a test: draws one page of a workspace to a PNG with the app's real fonts and no window, so a change
// can be looked at. `tool/shot` (at the repository's root) is how it is run; it sets these:
//   SHOT_AT         the page, as the app's `--at` (`encodeTarget`): home, issues, issues:ORB, issue:ORB-007,
//                   project:P-ORB-001, milestone:P-ORB-001/M1, library, settings, attention, agents, problems, doc:…
//   SHOT_OUT        the PNG to write
//   SHOT_THEME      dark (default) or light
//   SHOT_SIZE       the window, in points: 1400x900
//   SHOT_SCALE      pixels per point: 2
//   SHOT_TAPS       keys (`ValueKey<String>`) to click in order before the picture, separated by commas
//   SHOT_WORKSPACE  a workspace folder to show instead of the fixture; a copy is opened, never the folder itself
// What it cannot show: anything native (the window's buttons, menus, Mermaid, PDF, other windows) and motion.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/navigation_rules.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import '../test/support/fixture.dart';
import '../test/support/pump.dart';

/// Registers [family] from font [files], as pubspec.yaml does for the app; tests otherwise draw every glyph as a box.
Future<void> _loadFamily(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    loader.addFont(File(file).readAsBytes().then((bytes) => ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// A copy of [folder] under the system's temp folder: what is shown is never the workspace itself.
String _copyOf(String folder) {
  final to = Directory.systemTemp.createTempSync('tks_shot_ws_');
  for (final file in Directory(folder).listSync(recursive: true).whereType<File>()) {
    final relative = file.path.substring(folder.length + 1);
    // Trash and dot-folders (caches, version control) are not the workspace.
    if (relative.split('/').any((part) => part.startsWith('.') && part != '.templates')) continue;
    File('${to.path}/$relative')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(file.readAsBytesSync());
  }
  return to.path;
}

void main() {
  final env = Platform.environment;
  final at = env['SHOT_AT'] ?? 'home';
  final out = env['SHOT_OUT'] ?? '${Directory.systemTemp.path}/shot.png';
  final light = env['SHOT_THEME'] == 'light';
  final size = (env['SHOT_SIZE'] ?? '1400x900').split('x').map(double.parse).toList();
  final scale = double.parse(env['SHOT_SCALE'] ?? '2');
  final taps = (env['SHOT_TAPS'] ?? '').split(',').where((key) => key.isNotEmpty).toList();
  final folder = (env['SHOT_WORKSPACE'] ?? '').isEmpty ? null : env['SHOT_WORKSPACE'];

  testWidgets('shot $at', (tester) async {
    final target = decodeTarget(at);
    if (target == null) fail('"$at" names no page: see encodeTarget in lib/shell/navigation_rules.dart');

    await tester.runAsync(() async {
      const fonts = 'assets/fonts';
      await _loadFamily('Inter', [
        for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) '$fonts/Inter-$w.ttf',
      ]);
      await _loadFamily('InterDisplay', [
        for (final w in ['SemiBold', 'Bold']) '$fonts/InterDisplay-$w.ttf',
      ]);
      const menlo = '/System/Library/Fonts/Menlo.ttc';
      if (File(menlo).existsSync()) await _loadFamily('Menlo', [menlo]);
      // The theme falls back to the system's font; a test has none, so that name draws what Inter lacks: emoji.
      const emoji = '/System/Library/Fonts/Apple Color Emoji.ttc';
      if (File(emoji).existsSync()) await _loadFamily('.AppleSystemUIFont', [emoji]);
    });
    debugDisableShadows = false;
    addTearDown(() => debugDisableShadows = true);
    tester.view.physicalSize = Size(size[0] * scale, size[1] * scale);
    tester.view.devicePixelRatio = scale;
    addTearDown(tester.view.reset);

    final workspace = folder == null ? copyFixture(fixedName: 'tks_shot_ws') : _copyOf(folder);
    final support = Directory.systemTemp.createTempSync('tks_shot_support_');
    final repository = WorkspaceRepository(supportDir: support.path)..userName = 'Tyler';
    // The fixture is drawn as of its own day (its claims are live then); a real workspace as of now.
    if (folder == null) repository.clock = Clock.fixed(fixtureNow, offset: const Duration(hours: -5));
    await tester.runAsync(() async {
      await repository.open(workspace);
      await repository.problemsReady;
      await repository.searchSynced;
    });
    if (repository.workspace?.info.canInitialize ?? true) fail('${folder ?? workspace} is not a TickifyAI workspace');

    final nav = Nav()..go(target);
    await tester.pumpWidget(
      TickifyApp(
        brightness: light ? Brightness.light : Brightness.dark,
        home: Shell(
          repository: repository,
          nav: nav,
          main: mainViews(repository, nav, () => Home(repository: repository, nav: nav)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in taps) {
      final it = find.byKey(ValueKey(key));
      if (it.evaluate().isEmpty) fail('nothing on the page has the key "$key"');
      await tester.tap(it.first);
      await tester.pumpAndSettle();
    }

    // The golden matcher is what rasterizes a widget in a test; told to update, it writes the picture.
    final updating = autoUpdateGoldenFiles;
    autoUpdateGoldenFiles = true;
    try {
      await expectLater(find.byType(TickifyApp), matchesGoldenFile(Uri.file(File(out).absolute.path)));
    } finally {
      autoUpdateGoldenFiles = updating;
    }

    // Background work (search index, lint) ends before its folders go: test/README.md.
    await tester.pumpWidget(const SizedBox());
    await stopRepository(tester, repository);
    Directory(workspace).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });
}
