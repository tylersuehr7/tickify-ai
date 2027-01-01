# Working in tickifyai

TickifyAI is an offline, Linear-style tracker whose database is Markdown in an Obsidian vault.
The board is the TickifyAI pod (`TIC`) of the SuehrStudiosVault workspace (add it with
`--add-dir ~/TopSecret/SuehrStudiosVault`):

- Pod: `Pods/TIC/README.md` (statuses, labels, claims); its issues are `Pods/TIC/Issues/TIC-###.md`, its documents
  `Pods/TIC/Library/`
- Format spec: `format/v2.md` in this repo (normative, rules `F-n`); `format/CHANGELOG.md` says what changed since
  version 1 and how `tickify migrate` converts a workspace; `format/v1.md` is kept for reference
- `TD-n` and `TDP §n` in comments are the MVP's Technical Design Proposal, and ids such as `UX-1` or `ED-0` its
  Product Requirements Document. Both were in the workspace this board replaced and are not in the vault now: the
  comment, the code and its tests are what there is to go by.

## Rules

- **Never write to a real vault in place.** Tests and spikes run on generated workspaces or on copies under a temp
  directory, never on a real one (SuehrStudiosVault included). The board is changed only as "Working an issue"
  below says.
- **`tickify_core` is pure Dart** (TD-2): no Flutter, `dart:ui`, `dart:ffi`, `dart:mirrors`, and no dependency outside `collection`, `crypto`, `meta`, `path`, `yaml`. `test/boundary_test.dart` enforces it.
- **`tool/check` must pass** before an issue goes to `In Review`: format, `dart analyze --fatal-infos`, every
  package's tests. It runs every step and ends with a line for each. While working, `tool/check --fast` runs format,
  analyze and the quick tests of what the change touches, and says what it left out.
- The layout rules below are checked, not remembered: `tickify_app/test/boundary_test.dart` (OS calls only in
  `data/platform.dart`, no widget import in a `*_rules.dart`, a test for every rules file and view model, which
  folder imports which, no wall-clock read, file length, comment width) and `tickify_core/test/boundary_test.dart`.
  A table or baseline there changes only on purpose.
- To see a change, `tool/shot <page>` draws one page of the app with its real fonts and no window, to a PNG
  (`tool/shot issues --light --tap filter-Triage`). `tickify_app/test/README.md` has how the app's tests are laid
  out and the traps in them.
- `.claude/` holds what Claude Code runs with here: a hook that formats a Dart file after each edit
  (`tool/hooks/format_on_edit.py`), the commands allowed without asking, and three skills: `check` (prove a change
  is green, and what may never be done to pass), `look` (see a page before and after) and `rule-from-a-mistake`.
- Tests first. Anything that changes how a file is written gets a before/after golden test (TD-14, PRD ED-0).
- Performance claims are measured, not estimated; the number and how it was taken go in the issue's Log.

## App code layout (`tickify_app/lib`)

- `application/`: the app root, appearance settings, the version.
- `common/`: shared, feature-free code: theme tokens, the widget kit (`common/widgets.dart` is the barrel),
  Markdown rendering, the picker, motion helpers.
- `data/`: the data layer. `WorkspaceRepository` is the open workspace and every change to it (apply, undo, redo,
  lint, search); `RecentWorkspaces`, `LintRunner`, the loader, the watcher and `platform.dart` (OS calls, each a
  function value so tests can replace it) sit beside it.
- One folder per feature: `shell/`, `start/`, `home/`, `agents/` (who is working on what: claims, `waiting_on`, agents'
  Log lines), `issues/`, `projects/`, `documents/` (a document's status and versions, its page, Compare, the New document dialog),
  `library/` (the Libraries: the workspace's `Library/`, each pod's `Pods/<ID>/Library/` and each project's
  `<project>/Library/`, its Library tab: documents in folders with a status and version, format/v2.md F-33/F-34), `settings/`, `problems/`, `ai/`,
  `mermaid_viewer/`, `easter_eggs/` (hidden extras; the app only knows a `Finish`, each one's look stays in there). `document_editor/` is the Markdown editor that documents, project
  overviews and milestones share: its view, view model, editing rules (pure, unit-tested), the block model, how
  notes render embeds, the outline, "Linked from", the History panel and Share (export as HTML or PDF). How big
  notes' text is (Settings › Editor) is a `ProseStyle` in `common/markdown/prose_style.dart`, kept in
  `AppSettings`. `mermaid_viewer/` is Mermaid: the diagram card, its theme (made from the app's), and the
  full-screen viewer; the editor, issue pages and Share use it.
- Native macOS pieces live in `macos/Runner/MainFlutterWindow.swift`, each behind a hook in `data/platform.dart` that
  tests replace: clipboard images and file drops (`tickify/pasteboard`), Mermaid drawing with the bundled
  `assets/mermaid/mermaid.min.js` (`tickify/mermaid`), PDF printing (`tickify/export`), and windows
  (`tickify/window`: File › New Window opens another window with its own Flutter engine, started with
  `--workspace=<folder> --at=<page>`, which `main` reads; the windows share nothing but the workspace's files and
  the support folder. The File menu's New Tab, New Window and Close Tab reach the window in front as `command`).
- Note history (earlier versions, for the History panel) is kept in the app's support folder, never in the
  workspace: `data/note_history.dart`. Inside a feature: views, a `*_rules.dart` of pure functions (business rules, unit-tested in
  `test/rules/`), and a `*_view_model.dart` (a `ChangeNotifier`) where the screen has state and logic of its own
  (tested in `test/view_models/`). Views take `repository` and `nav` explicitly.
- `Nav` is the session's UI state: the window's tabs (each a page with its own Back and Forward; `nav.current` is
  the page of the tab shown), the issue selection (`nav.selection`), and what each view remembers (`nav.memory`).
  Nothing in it touches files. A ⌘-click opens where it goes in a new tab: the shell sets `nav.opensInNewTab` for
  the length of the click, and the next `nav.go` uses it up. `shell/tab_strip.dart` is the strip, shown with two
  tabs or more; `tabTitle`, `encodeTarget` and `decodeTarget` are in `shell/navigation_rules.dart`.
- The window's chrome is the shell's: `shell/sidebar.dart` (five workspace tiles, glyphs with a tooltip: Home, Issues,
  Library, Agents, Needs attention; then the pods, each with Issues, Projects and Library; what it lists is
  `sidebarEntries` in `shell/navigation_rules.dart`) and `shell/window_toolbar.dart` (the toolbar beside the window
  buttons, over the top of the sidebar: the button that hides the sidebar, ⌘\; Back; Forward; search). The canvas
  runs to the top of the window, and starts below the toolbar while the sidebar is hidden. The window buttons are
  placed natively to sit in that strip (`placeWindowButtons` in `MainFlutterWindow.swift`).
- Preferences about what views show (whether the sidebar is folded, what the Library and the workspace's Issues
  list) are in `nav.memory`, which the views read. Whatever changes one calls `nav.memoryChanged()`; the shell keeps
  them in `AppSettings` for the next launch. Nothing else writes those settings.
- The time is the repository's: `repository.clock.now()`, or a `now` argument in a rule. Nothing in `lib/` reads
  `DateTime.now()` (tests stop the clock at `fixtureNow`).
- Issues: there is no Triage page. Triage is a status, and a filter on every Issues list (its count is the Issues
  tile's badge). The workspace's Issues (`WorkspaceIssuesTarget`) lists the issues in no pod (`NOPOD-###`, root `Issues/`,
  format/v2.md F-10), then each pod's and each project's (Settings › Issues turns those off).
  `issues/issue_quick_add.dart` is the "New issue" line on the workspace's, a pod's, a project's and a milestone's
  list (`IssueList(quickAdd: true)`; the list says so when a filter hides what it made).
- Where a rule goes: if it is about the workspace itself (statuses, progress, the note format, which edits to
  make) and the CLI could use it, it goes in `tickify_core` (`rules.dart`, `parse.dart`, `edit.dart`). A feature's
  `*_rules.dart` holds only what is about the app: views, navigation targets, glyphs, which editor to show.
- Rules of thumb: business rules never live inside a widget; a file stays under about 500 lines (split a big widget
  file into `part` files by section); names say what a thing is (`WorkspaceRepository`, not "controller").

## Working an issue (with the `tickify` CLI)

Install once: `tool/install-cli` (symlinks `build/tickify` into `~/.local/bin`). Set who you are for the session:
`export TICKIFY_AGENT=claude TICKIFY_SESSION=tic-<k>`. Run commands from inside `~/TopSecret/SuehrStudiosVault` (or
pass `--workspace`). Every command takes `--json` and `--dry-run`; exit codes: 0 ok, 1 usage, 2 not found, 3 refused by
a rule, 4 conflict, 5 workspace.

1. Pick and claim: `tickify next --pod TIC --claim` (the pod's own issues first, then its projects'; skips blocked,
   claimed and waiting issues; `--project <P-ID> [--milestone M<N>]` instead takes one project's, in work order),
   then `tickify set <ID> status "In Progress"`.
2. Read it: `tickify show <ID>` (criteria are numbered; the Log has earlier sessions' state).
3. Tests first, then the smallest implementation; `tool/check` green.
4. Evidence: `tickify check <ID> <n>` per criterion met, `tickify log <ID> "<what changed, numbers, what's left>"` once per
   session.
5. Finish: `tickify set <ID> status "In Review"` (refused while a criterion is open; removes your claim). Never `Done`:
   Tyler does that (refused for agents anyway).
6. Blocked on a decision: `tickify log` the question, `tickify set <ID> waiting_on +Human`, take the smallest reversible
   option if work can continue, and say so. Design decisions are Tyler's.
7. Before ending the session: `tickify lint` must report no problems (fix with `tickify lint --fix` where offered).

Other commands: `tickify new "<title>" --pod TIC [--label …]` (an issue of the pod's own, which starts in Triage; or
`--project <P-ID> --milestone M<N> --parent <epic>` for one in a project; with neither, an issue in no pod,
`NOPOD-###` in the workspace's `Issues/`),
`tickify section <ID> "<Section>" ("<text>" | --file <path>)` (writes a prose section: Description, Scope,
Findings…; an optional one is added when first written and removed when emptied),
`tickify guide [--write]` (prints the guide for agents; `--write` puts it in the workspace's `AGENTS.md`, format/v2.md
F-39),
`tickify set <ID> <key> <value|+item|-item|null>`, `tickify move <ID> --project <P-ID> | --pod <KEY> | --no-pod |
--triage` (another pod gives it that pod's next ID; the old one is kept as an alias and still works in every
command), `tickify add-criterion`, `tickify list [--ready]`,
`tickify release`, `tickify library list|new|mkdir|mv|rename|rm [--pod <KEY> | --project <P-ID>]` (the workspace's
Library, `Library/`, a pod's, `Pods/<ID>/Library/`, or a project's, `<project>/Library/`; trash goes to `.trash/`),
`tickify doc list|new|status|new-version` (documents in a library: a status and versions, format/v2.md F-34/F-35;
`doc new --pod|--project|--library [--folder]` goes in that Library; agents draft and make versions, never set a final
status such as Approved: Tyler does).
`tickify migrate [--to <folder> | --in-place] [--dry-run]` converts a format 1 workspace to format 2 (by default into
a copy beside it, `<workspace>-v2`; the original is left as it is).
Prose sections can also be edited by hand; keep the file in format v2 (`format/v2.md`). An epic has no criteria:
it is finished when its issues are.
