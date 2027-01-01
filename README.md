# TickifyAI

[![check](https://github.com/tylersuehr7/tickify-ai/actions/workflows/check.yml/badge.svg)](https://github.com/tylersuehr7/tickify-ai/actions/workflows/check.yml)

An offline Linear-style project tracker whose database is a folder of Markdown files. People use the macOS app, coding agents use the `tickify` command line, and both read and write the same plain notes, which any editor (Obsidian included) can open.

![A pod's issues, grouped by status](docs/screenshots/issues.png)

| | |
| --- | --- |
| ![The same issues as a board](docs/screenshots/board.png) | ![An issue: its criteria, what it blocks, and its Log](docs/screenshots/issue.png) |
| ![What agents are working on, and what waits on you](docs/screenshots/agents.png) | ![A milestone and how far along it is](docs/screenshots/milestone.png) |
| ![Commands and navigation, with Cmd+K](docs/screenshots/search.png) | ![The light appearance](docs/screenshots/issues-light.png) |

## Try it

You need macOS with Xcode, and the Flutter version in `.tool-versions`.

```sh
flutter pub get
cp -R fixtures/vault-v2 /tmp/tickify-sample     # a small made-up workspace: always open a copy
cd tickify_app
TICKIFY_OPEN=/tmp/tickify-sample flutter run -d macos
```

`tool/install-app` builds the release app and the CLI and installs them in `/Applications` and `~/.local/bin`.
`tool/install-cli` installs the CLI alone; `tickify --help` lists its commands, and `tickify guide` prints how an agent
works issues with it.

## What is here

- `tickify_core/`: the workspace format and every rule and edit (pure Dart).
- `tickify_cli/`: the `tickify` command line, for people and agents.
- `tickify_app/`: the macOS app (Flutter). [Its README](tickify_app/README.md) says how to run and test it.
- `format/`: the workspace format. [`v2.md`](format/v2.md) is the spec; `CHANGELOG.md` has what changed since version 1
  and how a workspace is converted.
- `fixtures/`: made-up workspaces for the tests, and for trying things on.
- `docs/screenshots/`: pictures of the app, drawn from `fixtures/vault-v2` with `tool/shot`.
- `tool/`: `check` (the gate: format, analyze, every test; `--fast` while working), `shot` (one page of the app as a
  PNG, with no window), the two installers, the benchmarks, and `hooks/` (what `.claude/settings.json` runs).

[AGENTS.md](AGENTS.md) has the rules the code keeps to and how the app is laid out, for people as much as for agents.

## License

[MIT](LICENSE), © 2026 Tyler R. Suehr. Bundled with the app under their own licenses:
[Inter](tickify_app/assets/fonts/Inter-LICENSE.txt) (SIL Open Font License 1.1) and
[Mermaid](tickify_app/assets/mermaid/LICENSE) (MIT).

The Suehr Studios name and logo (`tickify_app/assets/suehr-studios-full-logo.svg`) are not covered by the MIT license:
all rights reserved. Replace the logo if you distribute your own version of the app.
