# tickify_app

The TickifyAI desktop app: Flutter, macOS. It opens a workspace (a folder of Markdown in format 2, `format/v2.md`)
and reads and writes it through `tickify_core`, the same code the `tickify` CLI uses.

Run these from this folder unless they start with `tool/`, which is at the repository's root.

- **Run:** `flutter run -d macos`. The debug build is named TickifyAI Dev and keeps its settings apart from the
  installed app's. `TICKIFY_OPEN=<folder> flutter run -d macos` opens that workspace. Open a copy of a workspace
  while developing, not one you rely on.
- **Install for daily use:** `tool/install-app` (builds the release app and the CLI).
- **Test:** `flutter test`, or `tool/check --fast` for the quick tests of what you changed. `tool/check` is the gate.
  How the tests are organised, and the traps in them: [test/README.md](test/README.md).
- **Look at a page without a window:** `tool/shot <page>` draws it to a PNG with real fonts
  (`tool/shot issues --light`). Its header lists the pages and options.

How `lib/` is laid out (one folder per feature, rules and view models, the data layer, the native pieces) is in
[AGENTS.md](../AGENTS.md) under "App code layout". `test/boundary_test.dart` enforces the parts of it that can be
checked.
