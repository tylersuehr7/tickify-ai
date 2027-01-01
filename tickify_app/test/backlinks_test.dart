import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/home/home_page.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';

import 'support/fixture.dart';
import 'support/pump.dart';

/// "Linked from" on documents and issues: who mentions this note, with the line that does.
void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });

  var tests = 0;
  Future<({WorkspaceRepository c, Nav nav})> boot(WidgetTester tester, NavTarget at) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = copyFixture(fixedName: 'tks_golden_backlinks_${++tests}');
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    temps.addAll([ws, support]);
    final c = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    addTearDown(() => stopRepository(tester, c));
    await tester.runAsync(() async {
      await c.open(ws);
      await c.problemsReady;
      await c.searchSynced;
    });
    final nav = Nav()..go(at);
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
    return (c: c, nav: nav);
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  const design = 'Pods/ORB/Projects/P-ORB-001/Library/Design.md';

  testWidgets('a document lists the notes that mention it, with the lines; a click opens one', (tester) async {
    final (c: _, :nav) = await boot(tester, const DocTarget('Pods/ORB/Library/Vision.md'));
    expect(key('backlinks'), findsOneWidget);
    expect(find.descendant(of: key('backlinks'), matching: find.text('Linked from')), findsOneWidget);
    expect(key('backlink-$design'), findsOneWidget);
    expect(find.descendant(of: key('backlink-$design'), matching: find.textContaining('Heading: ')), findsOneWidget);
    await expectLater(find.byType(Shell), matchesGoldenFile('goldens/backlinks_dark.png'));
    await tester.tap(key('backlink-$design'));
    await tester.pumpAndSettle();
    expect(nav.current, const DocTarget(design));
  });

  testWidgets('an issue lists who mentions it (a document, its epic); a note nobody mentions shows nothing', (
    tester,
  ) async {
    final (:c, :nav) = await boot(tester, const IssueTarget('ORB-003'));
    expect(key('backlink-$design'), findsOneWidget);
    expect(key('backlink-${c.workspace!.issue('ORB-001')!.path}'), findsOneWidget);
    nav.go(const IssueTarget('ORB-019'));
    await tester.pumpAndSettle();
    expect(key('backlinks'), findsNothing);
  });
}
