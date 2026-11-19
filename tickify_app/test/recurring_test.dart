import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

/// Recurring issues in the app (format/v1.md F-38): made when the workspace opens (not on the undo stack), and kept in
/// Settings: make one, set its schedule and where its issues go.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var k = 0; k < 240 && !done(); k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  }

  Finder key(String k) => find.byKey(ValueKey(k));

  testWidgets('a due one is made on open; Settings makes one and sets its schedule and where it goes', (tester) async {
    tester.view.physicalSize = const Size(1600, 3200); // tall: Settings' workflow tables are built
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture();
    temps.add(ws);
    Directory('$ws/Orbit/Templates/Recurring').createSync(recursive: true);
    const weekly = 'Orbit/Templates/Recurring/Weekly review.md';
    File('$ws/$weekly').writeAsStringSync(
      '---\nrecurs: weekly on Mon\ncreated: 2026-11-01\n---\n\n# Weekly review\n\n## Acceptance criteria\n\n'
      '- [ ] Triage the inbox\n',
    );
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.add(support);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    c.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00')); // a Thursday
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
    });
    final nav = Nav();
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
    await until(tester, () => c.workspace!.issue('ORB-021') != null);

    // Opening made Monday's: once, said so, and not something ⌘Z takes back.
    expect(c.workspace!.issue('ORB-021')!.title, 'Weekly review 2026-11-09');
    expect(c.notice.value?.text, 'Recurring: made ORB-021 Weekly review 2026-11-09');
    expect(c.canUndo, isFalse);
    expect(await tester.runAsync(c.createDueRecurring), isEmpty); // nothing more is due

    // Settings: its row says when the next comes.
    nav.go(const SettingsTarget());
    await tester.pumpAndSettle();
    await tester.tap(key('settings-team'));
    await tester.pumpAndSettle();
    await tester.tap(key('pick-ORB'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('recurring-detail-$weekly')).data, 'Weekly on Monday · Triage · next Nov 16');

    // Make one; it starts weekly on Monday, into Triage.
    await tester.enterText(find.descendant(of: key('add-recurring'), matching: find.byType(EditableText)), 'Standup');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    const standup = 'Orbit/Templates/Recurring/Standup.md';
    await until(tester, () => key('recurring-$standup').evaluate().isNotEmpty);

    // Schedule: weekdays, from the suggestions.
    await tester.tap(key('recurring-schedule-$standup'));
    await tester.pumpAndSettle();
    await tester.tap(key('pick-weekdays'));
    await until(tester, () => File('$ws/$standup').readAsStringSync().contains('recurs: weekdays'));

    // A schedule that doesn't read is refused in the picker, saying what would.
    await tester.tap(key('recurring-schedule-$standup'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: key('picker'), matching: find.byType(EditableText)), 'fortnightly');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('Not a schedule'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Where: a project of the team. (Made today, on a weekday, it is due today: the next open or wake makes it.)
    await tester.tap(key('recurring-where-$standup'));
    await tester.pumpAndSettle();
    await tester.tap(key('pick-P-ORB-002'));
    await until(tester, () => File('$ws/$standup').readAsStringSync().contains('project: P-ORB-002'));
    await until(
      tester,
      () => tester.widget<Text>(key('recurring-detail-$standup')).data == 'Weekdays · P-ORB-002 · due today',
    );
    await tester.pump(const Duration(seconds: 5)); // the notice's timer
  });
}
