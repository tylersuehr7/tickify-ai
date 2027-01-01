---
name: look
description: Look at how the TickifyAI app draws a page before and after a change, with no window. Use when a change touches a view, a widget in common/, the theme, a size, a color or a layout, when a golden test fails, or when asked how something looks. Covers tool/shot (one page to a PNG with real fonts), what the goldens are for, and what to do when the result looks worse.
---

# Look at a change to the app

Tests pass on a screen that got worse. A change to how the app looks is proved by pictures, looked at, before and
after. Hot reload is for the person at the window; an agent cannot see that window and must not touch it.

## One page, as a picture

From the repository root:

```sh
tool/shot issues                                   # build/shots/issues-dark.png
tool/shot issues --light --tap filter-Triage --out /tmp/triage.png
tool/shot issue:ORB-007 --size 1400x900 --scale 2
```

- The page is what the app's `--at` takes: `home`, `issues`, `issues:ORB`, `issue:ORB-007`, `project:P-ORB-001`,
  `milestone:P-ORB-001/M1`, `library`, `library:ORB`, `projects:ORB`, `settings`, `attention`, `agents`,
  `problems`, `doc:<path>`.
- `--tap <key>` clicks a widget by its `ValueKey` before the picture; repeat it for several, in order. Find keys
  with `grep "ValueKey('" tickify_app/lib`.
- It shows the fixture (`fixtures/vault-v2`) at the fixture's date. `--workspace <folder>` shows a copy of that
  folder instead; the folder itself is never opened.
- It takes about four seconds, draws real fonts, and opens no window. Read the PNG it prints the path of.
- It shows what Flutter draws: nothing native (the window buttons, menus, Mermaid diagrams, PDF) and no motion.
  Say so when the change is one of those: it was not looked at.

**Before and after.** Take the picture before the change (or from a clean worktree), make the change, take it
again, and look at both. When the result is worse, hold the change and say what got worse; do not ship it because
the tests pass.

## The goldens

`tickify_app/test/goldens/*.png` are for regression, not for looking: the test font draws every letter as a block,
so they show layout and color and never wording or type.

- **A golden fails and the look was not meant to change:** the change broke something. Open
  `tickify_app/test/failures/<name>_masterImage.png`, `_testImage.png` and `_isolatedDiff.png`, find what moved, and
  fix the code.
- **A golden fails and the look was meant to change:** look at the page with `tool/shot` first. Then update only
  the test that moved (`flutter test --update-goldens test/<file> --plain-name "<test>"`), open every reference that
  changed, and say in the report which ones moved and why.
- **A small difference on every page at once** is usually the sidebar: a badge counts something that depends on
  the date. A test's repository takes `fixtureClock` (`test/support/fixture.dart`); nothing in `lib/` reads the wall
  clock.
- `tickify_app/test/README.md` has the other traps: the fake clock, folders' names in the path bar, fonts.

## The look itself

- Colors, sizes and motion are tokens in `tickify_app/lib/common/theme.dart`, and shared widgets are the kit in
  `common/widgets.dart`. A view uses those; a new color or size is a token first.
- First-run and empty surfaces are held to the Start view's craft (`tickify_app/lib/start/start_view.dart`): colors
  made from the accent, so the surface follows the setting; subtle motion, kept off under `flutter test` and reduced
  motion so tests can settle; short copy.
