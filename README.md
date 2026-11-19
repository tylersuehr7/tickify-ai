# Tickify AI

TickifyAI: an offline, Linear-style project tracker whose database is Markdown in an Obsidian vault.

Planning, design and the board live in the LinearVault workspace:
`~/TopSecret/LinearVault/TickifyAI/` (team `TAI`), project `P-TAI-001 MVP`.

- `tickify_core/`: the workspace format and every rule and edit (pure Dart); the spec is `format/v2.md` (what changed since
  version 1, and how a workspace is converted, is in `format/CHANGELOG.md`).
- `tickify_cli/`: the `tickify` command line, for people and agents.
- `tickify_app/`: the macOS app (Flutter).
- `tool/`: `check` (format, analyze, every test), `install-app` (build and install the app and CLI for daily use),
  `install-cli` (link the CLI for agent sessions).

> © 2026 Tyler R. Suehr
