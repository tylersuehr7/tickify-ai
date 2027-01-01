import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/mermaid_viewer/mermaid_diagram.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// ```mermaid blocks: drawn when reading, drawn below their code while editing, and a mistake says what is wrong.
void main() {
  final temps = <String>[];
  final render0 = renderMermaid;
  final asked = <String>[];
  final scales = <double>[];
  // A drawing that looks like one (two boxes and an arrow), for the goldens.
  Uint8List? picture;
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );
  setUp(() {
    asked.clear();
    scales.clear();
    renderMermaid = (code, {required theme, scale = 1}) async {
      asked.add(code);
      scales.add(scale);
      return code.contains('oops')
          ? (png: null, width: 0.0, height: 0.0, error: 'Parse error on line 2:\nExpecting arrow')
          : code.contains('big')
          ? (png: pixel, width: 3000.0, height: 1500.0, error: null) // wider than the window
          : (png: picture ?? pixel, width: 240.0, height: 120.0, error: null);
    };
  });
  tearDown(() {
    renderMermaid = render0;
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  test('the source of a ```mermaid block, and nothing for other blocks', () {
    expect(mermaidSource('```mermaid\nflowchart TD\n  A --> B\n```'), 'flowchart TD\n  A --> B');
    expect(mermaidSource('```mermaid\nflowchart TD'), 'flowchart TD'); // still being typed
    expect(mermaidSource('```dart\nvoid main() {}\n```'), isNull);
    expect(mermaidSource('flowchart TD'), isNull);
  });

  const path = 'Pods/ORB/Library/Arch.md';
  var tests = 0;
  Future<WorkspaceRepository> boot(WidgetTester tester, String body) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_mermaid_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.apply(CreateDocument('Pods/ORB/Library', 'Arch', body: body));
      await c.problemsReady;
      await c.searchSynced;
    });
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

  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('a diagram is drawn where its block is; editing it draws it again below the code as you type', (
    tester,
  ) async {
    await boot(tester, 'Intro.\n\n```mermaid\nflowchart TD\n  A --> B\n```');
    expect(key('mermaid-image'), findsOneWidget);
    expect(asked, ['flowchart TD\n  A --> B']);
    await tester.tapAt(tester.getTopLeft(key('block-2')) + const Offset(3, 6));
    await tester.pumpAndSettle();
    expect(key('mermaid-preview'), findsOneWidget);
    final field = tester.widget<EditableText>(
      find.descendant(of: key('block-editor'), matching: find.byType(EditableText)),
    );
    field.controller.text = '```mermaid\nflowchart TD\n  A --> C\n```';
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked.last, 'flowchart TD\n  A --> B'); // still typing: not yet
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(asked.last, 'flowchart TD\n  A --> C');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a mistake in a diagram says what Mermaid says about it', (tester) async {
    await boot(tester, '```mermaid\nflowchart TD\n  A oops B\n```');
    expect(key('mermaid-error'), findsOneWidget);
    expect(find.textContaining('Parse error on line 2: Expecting arrow'), findsOneWidget);
  });

  testWidgets('/diagram starts a flowchart to change, drawn below it', (tester) async {
    await boot(tester, 'Intro.');
    await tester.tap(key('doc-tail'));
    await tester.pumpAndSettle();
    final field = tester.widget<EditableText>(
      find.descendant(of: key('block-editor'), matching: find.byType(EditableText)),
    );
    field.controller.value = const TextEditingValue(text: '/diag', selection: TextSelection.collapsed(offset: 5));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final now = tester
        .widget<EditableText>(find.descendant(of: key('block-editor'), matching: find.byType(EditableText)))
        .controller;
    expect(now.text, '```mermaid\nflowchart TD\n  A[Start] --> B[Finish]\n```');
    expect(now.selection.baseOffset, now.text.lastIndexOf('\n```')); // ready to add the next step
    expect(key('mermaid-preview'), findsOneWidget);
    expect(asked.last, 'flowchart TD\n  A[Start] --> B[Finish]');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
  });

  Future<Uint8List> drawPicture() async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    const scale = 4.0;
    c.scale(scale);
    final fill = Paint()..color = const Color(0xFF2B2650);
    final edge = Paint()
      ..color = const Color(0xFF7366D6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    for (final r in [const Rect.fromLTWH(70, 8, 100, 36), const Rect.fromLTWH(70, 76, 100, 36)]) {
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(6));
      c
        ..drawRRect(rr, fill)
        ..drawRRect(rr, edge);
    }
    c.drawLine(const Offset(120, 44), const Offset(120, 76), edge..color = const Color(0xFF7D808C));
    final image = await rec.endRecording().toImage((240 * scale).round(), (120 * scale).round());
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }

  testWidgets('a diagram sits on a card; expand opens it full screen, sharper, to zoom and fit; Esc closes it', (
    tester,
  ) async {
    picture = await tester.runAsync(drawPicture);
    addTearDown(() => picture = null);
    await boot(tester, 'Intro.\n\n```mermaid\nflowchart TD\n  Plan --> Ship\n```\n\nAfter.');
    expect(key('mermaid-image'), findsOneWidget);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200))); // the picture decodes
    await tester.pump();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/mermaid_card_dark.png'));
    await tester.tap(key('mermaid-expand'));
    await tester.pumpAndSettle();
    expect(key('diagram-viewer'), findsOneWidget);
    expect(key('block-editor'), findsNothing); // the expand button is not a click into the block
    expect(scales.last, 4); // drawn again with more pixels, to stay sharp zoomed in
    await tester.pumpAndSettle();
    String zoom() =>
        tester.widget<Text>(find.descendant(of: key('diagram-zoom-reset'), matching: find.byType(Text))).data!;
    final fitted = zoom();
    expect(fitted, isNot('100%')); // fitted to the screen: a small diagram is shown larger
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/mermaid_diagram_viewer_dark.png'));
    await tester.tap(key('diagram-zoom-reset'));
    await tester.pumpAndSettle();
    expect(zoom(), '100%');
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pumpAndSettle();
    expect(zoom(), '125%');
    await tester.tap(key('diagram-zoom-out'));
    await tester.pumpAndSettle();
    expect(zoom(), '100%');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
    await tester.pumpAndSettle();
    expect(zoom(), fitted);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(key('diagram-viewer'), findsNothing);
    expect(key('mermaid-image'), findsOneWidget);
  });

  testWidgets('a diagram larger than the window fits below 100%, and every way of zooming says by how much', (
    tester,
  ) async {
    await boot(tester, '```mermaid\nflowchart LR\n  big --> diagram\n```');
    await tester.tap(key('mermaid-expand'));
    await tester.pumpAndSettle();
    String zoom() =>
        tester.widget<Text>(find.descendant(of: key('diagram-zoom-reset'), matching: find.byType(Text))).data!;
    double shown() => tester.getSize(key('diagram-full-image')).width; // laid out at its own size, then scaled
    double scaled() {
      final m = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!.value;
      return m.storage[0]; // the x scale: what is actually drawn
    }

    final fitted = zoom();
    expect(shown(), 3000);
    expect(scaled(), lessThan(1));
    expect(fitted, '${(scaled() * 100).round()}%'); // not 100%
    await tester.tap(key('diagram-zoom-out'));
    await tester.pumpAndSettle();
    expect(zoom(), '${(scaled() * 100).round()}%');
    expect(zoom(), isNot(fitted));
    await tester.tap(key('diagram-zoom-in'));
    await tester.pumpAndSettle();
    expect(zoom(), fitted);
    // The mouse wheel (the viewer's own zoom), then the buttons again: still in step.
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    final center = tester.getCenter(find.byType(InteractiveViewer));
    await tester.sendEventToBinding(mouse.hover(center));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -40)));
    await tester.pumpAndSettle();
    expect(zoom(), '${(scaled() * 100).round()}%');
    await tester.tap(key('diagram-zoom-reset'));
    await tester.pumpAndSettle();
    expect(scaled(), closeTo(1, 1e-9));
    expect(zoom(), '100%');
    await tester.tap(key('diagram-zoom-out'));
    await tester.pumpAndSettle();
    expect(zoom(), '80%');
    expect(scaled(), closeTo(.8, 1e-9));
    // Two quick clicks: the second steps from where the first ends.
    await tester.tap(key('diagram-zoom-in'));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(key('diagram-zoom-in'));
    await tester.pumpAndSettle();
    expect(zoom(), '125%');
  });
}
