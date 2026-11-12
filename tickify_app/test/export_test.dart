import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/document_editor/export.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// Sharing a note as a page (HTML, or a PDF printed from it), and its earlier versions.
void main() {
  final temps = <String>[];
  final pick0 = pickSaveFile, print0 = printPdf, render0 = renderMermaid;
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );
  tearDown(() {
    pickSaveFile = pick0;
    printPdf = print0;
    renderMermaid = render0;
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  const path = 'Orbit/Resources/Plan.md';
  const body =
      'Intro with **bold** and [[Vision]].\n\n- [x] done\n- [ ] next\n\n![[pic.png]]\n\n'
      '```mermaid\nflowchart TD\n  A --> B\n```\n\n![[Orbit/Projects/P-ORB-001 Engine/Board.base#M0]]\n\n<script>alert(1)</script>';

  Future<({WorkspaceRepository c, String ws})> workspace(WidgetTester? tester, {String name = 'export'}) async {
    final ws = copyFixture(fixedName: 'tks_golden_$name');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    Directory('$ws/Orbit/Resources').createSync(recursive: true);
    File('$ws/Orbit/Resources/pic.png').writeAsBytesSync(pixel);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    Future<void> open() async {
      await c.open(ws);
      await c.apply(const CreateDocument('Orbit/Resources', 'Plan', body: body));
      await c.problemsReady;
      await c.searchSynced;
    }

    tester == null ? await open() : await tester.runAsync(open);
    return (c: c, ws: ws);
  }

  test('a shared page stands alone: title, body, images and diagrams inside it, links as names, no scripts', () async {
    final (:c, :ws) = await workspace(null);
    const code = 'flowchart TD\n  A --> B';
    final html = noteHtml(
      c.workspace!,
      c.root!,
      path,
      diagrams: {code: (png: Uint8List.fromList(pixel), width: 120.0, height: 60.0, error: null)},
      at: DateTime(2026, 11, 12),
    );
    expect(html, contains('<title>Plan</title>'));
    expect(html, contains('<h1>Plan</h1>'));
    expect(html, contains('<strong>bold</strong>'));
    expect(html, contains('<span class="link">Vision</span>')); // a name: Vision.md is not part of the page
    expect(html, contains('checked'));
    expect(RegExp('data:image/png;base64,').allMatches(html).length, 2); // the picture and the diagram
    expect(html, contains('class="diagram"'));
    expect(html, contains('width="120"')); // its size in points, sharper than that
    expect(html, contains('M0 Foundations · ')); // the board embed as a list of its issues
    expect(html, isNot(contains('<script>alert'))); // typed HTML is shown as text, never run
    expect(html, contains('Shared from TickifyAI · 2026-11-12'));
    expect(mermaidSources(noteBodyText(c.workspace!.notes[path]!)), [code]);
    await c.searchSynced;
    await c.problemsReady;
    c.dispose();
  });

  Future<WorkspaceRepository> boot(WidgetTester tester, String name) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (:c, ws: _) = await workspace(tester, name: name);
    final nav = Nav()..go(const DocTarget(path));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(
          repository: c,
          nav: nav,
          main: mainViews(c, nav, () => Home(repository: c, nav: nav)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 200 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('Share › Export as HTML writes the page where you pick; Export as PDF prints the same page', (
    tester,
  ) async {
    final scales = <double>[];
    renderMermaid = (code, {required theme, scale = 1}) async {
      // The page on screen draws it dark; the shared page light, on white.
      if (!theme.dark && theme.variables['background'] == '#ffffff') scales.add(scale);
      return (png: Uint8List.fromList(pixel), width: 10.0, height: 10.0, error: null);
    };
    final out = Directory.systemTemp.createTempSync('tks_export_').path;
    temps.add(out);
    String? suggested;
    pickSaveFile = (name, ext) async => '$out/${suggested = name}';
    String? printed;
    printPdf = (html, to) async {
      printed = html;
      File(to).writeAsStringSync('%PDF');
    };
    final c = await boot(tester, 'export_ui');
    await tester.tap(key('share-button'));
    await tester.pumpAndSettle();
    expect(key('share-menu'), findsOneWidget);
    await tester.tap(key('export-html'));
    await until(tester, () => c.notice.value?.text == 'Exported Plan.html');
    expect(suggested, 'Plan.html');
    expect(scales, [2]); // drawn sharper, for print
    expect(File('$out/Plan.html').readAsStringSync(), contains('<h1>Plan</h1>'));
    await tester.tap(key('share-button'));
    await tester.pumpAndSettle();
    await tester.tap(key('export-pdf'));
    await until(tester, () => printed != null);
    expect(printed, contains('<h1>Plan</h1>'));
    expect(c.notice.value?.text, 'Exported Plan.pdf');
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });

  testWidgets('History lists the versions kept, shows what changed since one, and restores it', (tester) async {
    final c = await boot(tester, 'history_ui');
    final original = c.workspace!.notes[path]!.text;
    // An agent rewrites the document; the watcher brings it in.
    final rewritten = original.replaceFirst('Intro with', 'An agent rewrote this intro, with');
    File('${c.root}/$path').writeAsStringSync(rewritten);
    c.replace(c.workspace!.withText(path, rewritten));
    await tester.pumpAndSettle();
    await tester.tap(key('history-button'));
    await tester.pumpAndSettle();
    expect(key('history'), findsOneWidget);
    expect(key('version-0'), findsOneWidget);
    expect(find.textContaining('Before a change from outside the app'), findsOneWidget);
    expect(find.textContaining('Changes since this version: +1 −1 lines'), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/history_dark.png'));
    await tester.tap(find.text('Restore this version'));
    await until(tester, () => c.workspace!.notes[path]!.text.contains('Intro with **bold**'));
    expect(key('history'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
