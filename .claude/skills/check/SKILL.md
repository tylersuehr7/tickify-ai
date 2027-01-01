---
name: check
description: Prove a change to tickifyai is green before saying it is done. Use after any edit to tickify_core, tickify_cli, tickify_app, the fixtures or the repository's tools, and before a commit or moving an issue to In Review. Says which check a change needs, how to run it with tool/check, how to read a failure, and what may never be done to make a check pass.
---

# Prove a change is green

One command checks the tree. Run it from the repository root.

| When | Command | Takes about |
|---|---|---|
| After an edit, while working | `tool/check --fast` | half a minute to a minute and a half |
| Before a commit, and before an issue goes to In Review | `tool/check` | two minutes |

`--fast` runs format and analyze, then the quick tests of the packages the change touches (what differs from
`HEAD`, untracked files included): for the app, `test/rules`, `test/view_models`, the boundary test and the test
files that changed themselves. It ends by saying what it left out. A change to `tickify_core` or `fixtures/` is a
change to everything built on it.

## Reading the result

- One line a step: `PASS` or `FAIL`, with how long it took. Every step runs even after one fails, so one run shows
  everything that is wrong.
- Tests print failures only. Read the first failure, not the last line.
- A golden that differs leaves four pictures in `tickify_app/test/failures/`: the reference, what was drawn, and two
  diffs. Look at them before anything else (the `look` skill).
- A boundary test (`tickify_app/test/boundary_test.dart`, `tickify_core/test/boundary_test.dart`) says what to do
  instead in its message.
- The note about the `tickify` on the PATH is not a failure: the check is of the code, not of what is installed.
- `--fast` green is not the gate. Say which one was run when you report.

## What may not be done to pass

- **Never raise a baseline.** `longFiles` in both boundary tests only goes down. A file over its length is split,
  or something in it is made simpler.
- **Never add to an allow list or a table of a boundary test to let the tree through.** Fix the tree. If the rule is
  wrong, say so and stop on that point.
- **Never run `--update-goldens` to make a golden pass.** References change only when the look or the written file
  was meant to change, after each picture or file was looked at, and only for the test that moved:
  `flutter test --update-goldens test/<file> --plain-name "<test>"`; for the core, `UPDATE_GOLDENS=1 dart test
  test/<file> --name "<case>"`.
- **Never skip, filter or delete a failing test**, and never move a golden into `excluded` in
  `tickify_app/test/acceptance_test.dart` without the reason the UI cannot produce it.

## How to work

- Run the check, read the result, then commit, as separate commands. A chain that pipes the check into `tail` and
  commits after it hides a failure.
- Stage files by path. Somebody else may be editing the same checkout.
- Tests and spikes run on the fixture or on copies under a temp directory, never on a real vault.
- The checks show no window and build no app. Do not run `flutter run`, `flutter build` or `tool/install-app` in a
  checkout where somebody has the app running from it (`pgrep -fl "flutter_tools|TickifyAI"`), and do not replace
  the installed `tickify` without being asked.
- Report what was run, what was left out and what was not verified, in those words.
