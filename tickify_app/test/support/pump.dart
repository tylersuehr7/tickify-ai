// Waiting in widget tests, where the clock is fake.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/workspace_repository.dart';

/// Pumps until [done]: 50 ms at a time of real time (file writes and isolates run there) and of the test's clock
/// (an edit may wait on a timer), for up to twelve seconds. Then settles, and fails if [done] still is not true;
/// [context] adds what the test knows about why (the repository's last notice).
Future<void> pumpUntil(WidgetTester tester, bool Function() done, {String Function()? context}) async {
  for (var k = 0; k < 240 && !done(); k++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
  expect(done(), isTrue, reason: 'waited for it twelve seconds${context == null ? '' : '; ${context()}'}');
}

/// Opens [folder] in [repository] and waits for what follows in the background: lint, whose count the sidebar's foot
/// draws, and the search index. A golden drawn without the wait shows the count or not by how fast the computer is.
Future<void> openRepository(WidgetTester tester, WorkspaceRepository repository, String folder) =>
    tester.runAsync(() async {
      await repository.open(folder);
      await repository.problemsReady;
      await repository.searchSynced;
    });

/// Stops [repository]'s background work (lint, the search index) and waits for what was running, so that nothing
/// reads its workspace or writes its support folder when the test deletes them. For a widget test, in its body or
/// in an `addTearDown`. The wait is polled: a future made under the test's clock never completes inside `runAsync`.
/// Outside a widget test, `await repository.stopBackgroundWork()` is enough.
Future<void> stopRepository(WidgetTester tester, WorkspaceRepository repository) async {
  var stopped = false;
  unawaited(repository.stopBackgroundWork().whenComplete(() => stopped = true));
  for (var k = 0; k < 600 && !stopped; k++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
  // An editor saves as it is torn down. A save that landed during the wait scheduled lint again: drop that too.
  unawaited(repository.stopBackgroundWork());
  expect(stopped, isTrue, reason: 'the repository\'s background work was still running after twelve seconds');
}
