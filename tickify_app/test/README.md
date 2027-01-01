# The app's tests

Run from `tickify_app/`: `flutter test` (all), `flutter test test/rules` (a folder), `flutter test test/shell_test.dart`
(a file). `tool/check --fast` at the repository's root runs the quick ones for what you changed; `tool/check` is the
gate.

## What is where

| Where | What | Speed |
| --- | --- | --- |
| `test/rules/` | Pure functions: each feature's `*_rules.dart`, and other widget-free code. No widget is pumped. | fastest |
| `test/view_models/` | `ChangeNotifier`s against a real repository on a copy of the fixture. No widget is pumped. `support.dart` (`Opened`) opens the copy and cleans up. | fast |
| `test/*_test.dart` | Widget tests: a view or the whole shell on a copy of the fixture, clicked and typed into. Many end with a golden. | slower |
| `test/goldens/` | The pictures the widget tests compare against. | |
| `test/boundary_test.dart` | The layout rules of `lib/` (AGENTS.md): where OS calls live, what rules files import, which folder imports which, file length, that rules and view models have tests. | fastest |
| `test/support/fixture.dart` | `copyFixture()` (the fixture as files in a temp folder), `fixtureWorkspace()` (parsed, in memory), `fixtureNow` and `fixtureClock`. | |
| `test/support/pump.dart` | `pumpUntil(tester, () => …)`: waits for the repository in a widget test (real time and the test's clock, 50 ms at a time). `stopRepository(tester, repository)`: ends its background work before the test's folders go. | |

A new rule goes in a `*_rules.dart` with a test in `test/rules/`; a screen's state and logic go in a
`*_view_model.dart` with a test in `test/view_models/`. The boundary test fails when either has no test. Test a
behavior at the lowest of the three levels that can show it.

Every test runs on `fixtures/vault-v2` copied to a temp folder, or on a workspace it makes there. No test opens a real
workspace.

## Looking at a change

Goldens are not for reading. Flutter's tests draw every glyph as a box, so a golden shows layout, color and how long
a text is, not what it says. That makes them stable, and good at catching a change nobody meant.

For a picture you can read, `tool/shot <page>` (at the repository's root) draws one page with the app's real fonts
and no window, to a PNG under `build/shots/`: `tool/shot issues --light --tap filter-Triage`. Its header lists
the pages and options. It shows what Flutter draws: nothing native (window buttons, menus, Mermaid, PDF) and no
motion.

Someone may have this checkout's app open (`flutter run`, or the installed app). Do not build over it, and do not
click or type in it. To see a change, use `tool/shot` or a test; to drive a real window, start your own on a copy of
a workspace in a temp folder.

## When a golden fails

The failure writes what it drew, the golden, and their difference to `test/failures/`. Look at them first.

- The change is what you meant: update that one golden (`flutter test --update-goldens test/<file>_test.dart
  --plain-name '<test>'`), look at the new picture, and say in the issue's Log which goldens changed and why.
- It is not: the test found a bug. Fix the code.

Never run `--update-goldens` over the whole suite to get to green. It turns every unnoticed difference into the
expected picture. Delete `test/failures/` when you are done; it is not checked in.

## Traps

Each of these cost a session once.

**Widget tests run on a fake clock.** Inside `testWidgets`, timers and most futures only move when the test pumps.
Real file work needs `tester.runAsync`. Most of what follows comes from mixing the two.

- **Poll with `pump(const Duration(milliseconds: 50))`, not `pump()`.** Edits wait on timers (debounce, the watcher),
  and a `pump()` with no duration moves no clock. `pumpUntil` (`test/support/pump.dart`) waits for the repository
  this way: use it, do not write another.
- **Applying an edit from the UI and then awaiting it deadlocks.** `await tester.runAsync(() => repository.apply(…))`
  after a click that started an edit never returns: each waits for the other. Start the edit with `unawaited(…)` and
  poll the repository for the result.
- **Futures that UI-started work made belong to the fake clock.** `repository.searchSynced` and
  `repository.problemsReady`, after an open that a click started, never complete inside `runAsync`. Poll them:
  `future.then((_) => done = true)`, then pump until `done`.
- **Never cache a `Future` in a global or a static.** One made in a test's zone never completes in the next test,
  which then hangs. Cache the value (assets, the version), not the future.

**The repository works in the background.**

- **Stop it before deleting its folders.** `WorkspaceRepository.open` and `replace` start the search-index sync and
  lint and return; an edit lints again 300 ms later. Deleting the temp folders while one of them runs makes the
  delete fail ("Directory not empty"), or SQLite fail after the test has ended, blamed on whichever test runs next.
  It looks like random flakiness. In a widget test, `addTearDown(() => stopRepository(tester, repository))` where
  the repository is opened (`support/pump.dart`; it polls, because of the trap above). Anywhere else, `await
  repository.stopBackgroundWork()`. `Opened` in `test/view_models/support.dart` does it for view-model tests.
  `boundary_test.dart` fails a test file that makes a repository and never stops it.
- **An editor saves as it is torn down.** The save takes the workspace's lock. If the next test uses the same folder,
  it waits on that lock and hangs. Give each test its own folder (see the next trap).

**What a golden draws must be the same on every run.**

- **Paths.** Every test's temp folder is `/private/tmp/tickify_tests` (`flutter_test_config.dart`), not the computer's
  own, so a page that draws a path matches its golden on any Mac. Two runs of the suite at once would share it: don't.
  A view of the whole workspace draws the folder's name in its path bar. `copyFixture()` names its folder
  with hex digits, which the test font draws alike, so those are safe. A folder from `createTempSync` has random
  letters, and the test font draws some glyphs (`p`, a space) unlike the others: the golden then fails now and then by
  one glyph. For a golden that shows a path, use `copyFixture(fixedName: '…')`, with a different name in each test.
- **Lint.** It runs in the background after an open, and the sidebar's foot draws its count. Open with
  `openRepository(tester, repository, folder)` (`support/pump.dart`), which waits for it; a golden drawn without the
  wait passes on a fast Mac and fails now and then on a slow one. `boundary_test.dart` fails a test file that forgets.
- **Dates.** The fixture's stale claims, ages and "3 days ago" depend on today. Give the repository `fixtureClock`,
  and lint at `fixtureNow`, or the test fails on the day the wall clock passes what the fixture expects.

**Widgets and the platform.**

- **A view model made in `late final` keeps its first repository.** When a test pumps a second `Shell` with a new
  repository, `late final _vm = XViewModel(widget.repository, …)` still holds the old one. Make the model again in
  `didUpdateWidget` when `repository` or `nav` changed (Start, Settings, the issue list and the shell do).
- **OS calls are function values in `lib/data/platform.dart`**: `launcher`, `pickFolder`, `pickNewFolder`,
  `copyText`, the pasteboard, Mermaid, export and window hooks. A test replaces the ones it needs. Set them in
  `setUp`, not once at the top of `main`: a `tearDown` that restores the real one undoes a one-time assignment after
  the first test. A new OS call goes there as a hook; the boundary test fails on one made anywhere else.
- **Lists build only what is on screen.** A `ListView` does not build rows below the fold, so `find` does not see
  them. Make the test's window tall enough (Settings' lower sections need it), or scroll to the row first.
