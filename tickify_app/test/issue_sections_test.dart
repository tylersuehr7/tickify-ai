import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// The issue page's content: the Description, the optional sections and Add section, the Activity's lines.
void main() {
  const issue = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md';
  late String ws;
  late Directory support;
  late WorkspaceRepository c;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_');
    c = WorkspaceRepository(supportDir: support.path)
      ..clock = Clock.fixed(DateTime.parse('2026-11-19T14:32:05-05:00'), offset: const Duration(hours: -5));
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  String file() => File('$ws/$issue').readAsStringSync();

  /// The issue's text as the app has it (after its reload).
  String loaded() => c.workspace!.issue('ORB-007')!.note.text;
  void rewrite(String Function(String text) change) => File('$ws/$issue').writeAsStringSync(change(file()));
  String unstamped(String text) => text.replaceAll(RegExp(r'updated: \S+'), '');

  Future<Nav> pumpIssue(WidgetTester tester, {String id = 'ORB-007', String? root}) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await c.open(root ?? ws);
      await c.problemsReady; // the Problems count, before anything is drawn (goldens)
    });
    final nav = Nav()..go(IssueTarget(id));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: c, nav: nav, main: mainViews(c, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    return nav;
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue, reason: 'it happened');
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder editor(String section) =>
      find.descendant(of: key('section-editor-$section'), matching: find.byType(EditableText));

  Future<void> save(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  }

  /// The sections Add section offers, in the menu's order.
  List<String> offered(WidgetTester tester) => [
    for (final e in find.descendant(of: key('add-section-menu'), matching: find.byType(GestureDetector)).evaluate())
      if (e.widget.key case ValueKey<String>(:final value) when value.startsWith('add-section-'))
        value.substring('add-section-'.length),
  ];

  /// The page's section headings, top to bottom.
  List<String> shown(WidgetTester tester) {
    final sections = find.byWidgetPredicate(
      (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('section-ORB-007-'),
    );
    final at = {
      for (final e in sections.evaluate())
        (e.widget.key! as ValueKey<String>).value.substring('section-ORB-007-'.length): tester
            .getTopLeft(find.byWidget(e.widget))
            .dy,
    };
    return at.keys.toList()..sort((a, b) => at[a]!.compareTo(at[b]!));
  }

  testWidgets('an old `## Why` is the Description, and is renamed when it is edited', (tester) async {
    rewrite((t) => t.replaceFirst('## Description', '## Why'));
    await pumpIssue(tester);
    expect(key('section-ORB-007-Description'), findsOneWidget);
    expect(key('section-ORB-007-Why'), findsNothing);
    expect(find.text('Lint is needed.'), findsOneWidget);
    await tester.tap(key('section-edit-Description'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor('Description')).controller.text, 'Lint is needed.');
    await tester.enterText(editor('Description'), 'Drift goes unnoticed.');
    await save(tester);
    await until(tester, () => loaded().contains('Drift goes unnoticed.'));
    expect(file(), contains('## Description\nDrift goes unnoticed.\n\n## Scope\n'));
    expect(file(), isNot(contains('## Why')));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an issue with no Description has an empty one to fill in, first', (tester) async {
    rewrite((t) => t.replaceFirst('## Description\nLint is needed.\n\n', ''));
    await pumpIssue(tester);
    expect(shown(tester).first, 'Description');
    expect(find.text('What this is, and why it matters'), findsOneWidget);
    await tester.tap(key('section-edit-Description'));
    await tester.pumpAndSettle();
    await tester.enterText(editor('Description'), 'Lint finds drift.');
    await save(tester);
    await until(tester, () => loaded().contains('Lint finds drift.'));
    expect(file(), contains('(F-20).\n\n## Description\nLint finds drift.\n\n## Scope\n'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Add section lists the sections the issue lacks, in order; Findings is written in its place; '
      'emptied, it goes', (tester) async {
    await pumpIssue(tester);
    final before = file();
    expect(shown(tester), ['Description', 'Scope', 'Notes']);
    expect(key('section-ORB-007-Findings'), findsNothing);
    // It sits right under the Description, above the sections the issue already has.
    final add = tester.getRect(key('add-section'));
    expect(add.top, greaterThan(tester.getRect(key('section-ORB-007-Description')).bottom - 1));
    expect(add.bottom, lessThan(tester.getRect(key('section-ORB-007-Scope')).top + 1));
    await tester.ensureVisible(key('add-section'));
    await tester.tap(key('add-section'));
    await tester.pumpAndSettle();
    expect(offered(tester), ['Out of scope', 'Docs', 'Findings', 'Open questions']);
    expect(
      find.descendant(of: key('add-section-menu'), matching: find.text('What the research turned up')),
      findsOneWidget,
    );
    await tester.tap(key('add-section-Findings'));
    await tester.pumpAndSettle();
    // The box is there, after the criteria, with the cursor in it; nothing is written yet.
    expect(key('add-section-menu'), findsNothing);
    expect(shown(tester), ['Description', 'Scope', 'Notes', 'Findings']);
    expect(editor('Findings'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'section-Findings');
    expect(file(), before);
    await tester.enterText(editor('Findings'), 'Rules run in 3 ms.');
    await save(tester);
    await until(tester, () => loaded().contains('Rules run in 3 ms.'));
    expect(
      file(),
      contains('- [ ] Every LT-2 rule reports a coded problem.\n\n## Findings\nRules run in 3 ms.\n\n## Log\n'),
    );
    expect(editor('Findings'), findsNothing);
    expect(find.text('Rules run in 3 ms.'), findsOneWidget);
    // It is no longer offered.
    await tester.ensureVisible(key('add-section'));
    await tester.tap(key('add-section'));
    await tester.pumpAndSettle();
    expect(offered(tester), ['Out of scope', 'Docs', 'Open questions']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // Emptied: the heading goes too, and the file is as it was.
    await tester.tap(key('section-edit-Findings'));
    await tester.pumpAndSettle();
    await tester.enterText(editor('Findings'), '');
    await save(tester);
    await until(tester, () => !loaded().contains('## Findings'));
    expect(unstamped(file()), unstamped(before));
    expect(key('section-ORB-007-Findings'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a section added and left empty, or dropped with Esc, is not written and goes again', (tester) async {
    final nav = await pumpIssue(tester);
    final before = file();
    for (final leave in [LogicalKeyboardKey.escape, LogicalKeyboardKey.enter]) {
      await tester.ensureVisible(key('add-section'));
      await tester.tap(key('add-section'));
      await tester.pumpAndSettle();
      // The menu from the keyboard: down to the first one, Enter.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(shown(tester), ['Description', 'Scope', 'Out of scope', 'Notes']);
      expect(nav.selection.addingSection.value, (issue: 'ORB-007', section: 'Out of scope'));
      if (leave == LogicalKeyboardKey.escape) {
        await tester.sendKeyEvent(leave);
      } else {
        await save(tester);
      }
      await tester.pumpAndSettle();
      expect(shown(tester), ['Description', 'Scope', 'Notes'], reason: '$leave');
      expect(nav.selection.addingSection.value, isNull);
      expect(file(), before);
    }
  });

  testWidgets('the palette adds a section too (the keyboard\'s way)', (tester) async {
    await pumpIssue(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: key('palette-commands'), matching: find.byType(EditableText)),
      'add open questions',
    );
    await tester.pumpAndSettle();
    expect(key('palette-item-add-section-Open questions'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(editor('Open questions'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'section-Open questions');
    await tester.enterText(editor('Open questions'), 'Which rules are fixable?');
    await save(tester);
    await until(tester, () => loaded().contains('## Open questions\nWhich rules are fixable?\n\n## Log\n'));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an issue without Acceptance criteria shows none; a read-only page offers no sections', (tester) async {
    rewrite((t) => t.replaceFirst(RegExp(r'\n## Acceptance criteria\n[\s\S]*?(?=\n## Log)'), ''));
    final nav = await pumpIssue(tester);
    expect(find.text('Acceptance criteria'), findsNothing);
    expect(key('add-criterion'), findsNothing);
    await tester.ensureVisible(key('add-section'));
    await tester.tap(key('add-section'));
    await tester.pumpAndSettle();
    // Acceptance criteria is not offered until the core can make the section (`criteriaSectionCanBeAdded`).
    expect(offered(tester), ['Out of scope', 'Docs', 'Findings', 'Open questions']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    // An epic keeps its own sections.
    nav.go(const IssueTarget('ORB-010'));
    await tester.pumpAndSettle();
    expect(key('add-section'), findsNothing);
  });

  testWidgets('an epic has no criteria: no Exit criteria to add to; an old section is prose that goes when emptied', (
    tester,
  ) async {
    const epic = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-010.md';
    await pumpIssue(tester, id: 'ORB-010');
    expect(find.text('Exit criteria'), findsNothing);
    expect(find.text('Acceptance criteria'), findsNothing);
    expect(find.byKey(const ValueKey('add-criterion')), findsNothing);
    expect(find.byKey(const ValueKey('add-section')), findsNothing);

    // An epic written before: its section shows as the prose it is, with no boxes and no add field.
    final f = File('$ws/$epic');
    f.writeAsStringSync(
      f.readAsStringSync().replaceFirst('## Issues', '## Exit criteria\n- [ ] All shipped.\n\n## Issues'),
    );
    await tester.runAsync(() => c.reload());
    await tester.pumpAndSettle();
    expect(find.text('Exit criteria'), findsOneWidget);
    expect(find.byKey(const ValueKey('criterion-0')), findsNothing);
    expect(find.byKey(const ValueKey('add-criterion')), findsNothing);
    expect(c.workspace!.issue('ORB-010')!.note.criteria, isEmpty);
  });

  testWidgets('Activity: a person is Human; a line with a time shows it, an older one its date alone', (tester) async {
    await pumpIssue(tester, id: 'ORB-003');
    final activity = key('activity');
    Finder inActivity(String text) => find.descendant(of: activity, matching: find.text(text));
    expect(inActivity('Nov 3, 2026'), findsOneWidget);
    expect(inActivity('Nov 5, 2026'), findsOneWidget);
    expect(inActivity('Human'), findsOneWidget);
    expect(inActivity('⚙ agent'), findsOneWidget);
    expect(inActivity('Tyler'), findsNothing);
    await tester.ensureVisible(key('log-composer'));
    await tester.enterText(
      find.descendant(of: key('log-composer'), matching: find.byType(EditableText)),
      'Looks good.',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, () => c.workspace!.issue('ORB-003')!.note.log.length == 3);
    expect(c.workspace!.issue('ORB-003')!.note.log.last.time, '14:32');
    expect(inActivity('Nov 19, 2026, 14:32'), findsOneWidget);
    expect(inActivity('Human'), findsNWidgets(2));
    expect(find.byType(TChip), findsWidgets);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('goldens: an issue with several sections; the Add section menu', (tester) async {
    final root = copyFixture(fixedName: 'tks_golden_issue_sections');
    addTearDown(() => Directory(root).deleteSync(recursive: true));
    File('$root/$issue').writeAsStringSync(
      File('$root/$issue')
          .readAsStringSync()
          .replaceFirst(RegExp(r'## Notes\n[\s\S]*~~~\n\n'), '')
          .replaceFirst(
            '## Log\n- 2026-11-04: created.',
            '## Findings\nThe slow rules read every file twice.\n\n'
                '- Link rules: 41 ms of 60.\n- Frontmatter rules: 6 ms.\n\n'
                '## Open questions\nShould `--fix` rewrite links whose case is wrong, or only report them?\n\n'
                '## Log\n- 2026-11-04: created.\n- 2026-11-18 09:05 (claude, session orb-m0-4): measured the rules.\n'
                '- 2026-11-19 14:32 (Human): link rules first.',
          ),
    );
    await pumpIssue(tester, root: root);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/issue_sections_dark.png'));
    await tester.tap(key('add-section'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/issue_add_section_dark.png'));
  });
}
