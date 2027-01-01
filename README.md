# Tickify AI

TickifyAI: an offline, Linear-style project tracker whose database is Markdown in an Obsidian vault.

The board is the TickifyAI pod (`TIC`) of the SuehrStudiosVault workspace: `~/TopSecret/SuehrStudiosVault/Pods/TIC/`.
`AGENTS.md` says how to work an issue from it.

- `tickify_core/`: the workspace format and every rule and edit (pure Dart); the spec is `format/v2.md` (what changed since
  version 1, and how a workspace is converted, is in `format/CHANGELOG.md`).
- `tickify_cli/`: the `tickify` command line, for people and agents.
- `tickify_app/`: the macOS app (Flutter).
- `tool/`: `check` (the gate: format, analyze, every test; `--fast` while working), `shot` (one page of the app as a
  PNG, with no window), `install-app` (build and install the app and CLI for daily use), `install-cli` (link the CLI
  for agent sessions), `hooks/` (what `.claude/settings.json` runs: a Dart file is formatted after an agent edits it).

> © 2026 Tyler R. Suehr
