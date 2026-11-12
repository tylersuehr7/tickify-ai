import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/document_editor/mermaid_diagram.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// ```mermaid blocks: drawn when reading, drawn below their code while editing, and a mistake says what is wrong.
void main() {
  final temps = <String>[];
  final render0 = renderMermaid;
  final asked = <String>[];
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );
  setUp(() {
    asked.clear();
    renderMermaid = (code, {required dark}) async {
      asked.add(code);
      return code.contains('oops')
          ? (png: null, width: 0.0, height: 0.0, error: 'Parse error on line 2:\nExpecting arrow')
          : (png: pixel, width: 240.0, height: 120.0, error: null);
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

  const path = 'Orbit/Resources/Arch.md';
  var tests = 0;
  Future<WorkspaceRepository> boot(WidgetTester tester, String body) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_mermaid_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    await tester.runAsync(() async {
      await c.open(ws);
      await c.apply(CreateDocument('Orbit/Resources', 'Arch', body: body));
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
}
