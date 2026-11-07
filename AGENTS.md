# Working in tickifyai

TickifyAI is an offline, Linear-style tracker whose database is Markdown in an Obsidian vault.
The plan, design and board live in the LinearVault workspace (add it with `--add-dir ~/TopSecret/LinearVault`):

- Team: `TickifyAI/README.md` (workflow, statuses, labels, numbering, claims)
- Project: `TickifyAI/Projects/P-TAI-001 MVP/README.md`
- Design: `…/Resources/Technical Design Proposal.md` (TD-n, §4.1 format, §4.2 API); requirements: `…/Product Requirements Document.md`
- Format spec: `FORMAT.md` in this repo (normative, rules `F-n`)
- Session prompts: `…/Resources/Prompts/Milestone Prompts.md`

## Rules

- **Never write to `~/TopSecret/knowledgebase`.** It is read-only reference. Tests and spikes run on generated workspaces or on copies under a temp directory, never on a real vault in place (LinearVault included).
- **`tickify_core` is pure Dart** (TD-2): no Flutter, `dart:ui`, `dart:ffi`, `dart:mirrors`, and no dependency outside `collection`, `crypto`, `meta`, `path`, `yaml`. `test/boundary_test.dart` enforces it.
- **`tool/check` must pass** before an issue goes to `In Review`: format, `dart analyze --fatal-infos`, every package's tests.
- Tests first. Anything that changes how a file is written gets a before/after golden test (TD-14, PRD ED-0).
- Performance claims are measured, not estimated; the number and how it was taken go in the issue's Log.

## Working an issue

1. Claim it: `claimed_by: claude/<session>`, `claimed_at` (ISO 8601), `status: In Progress`, bump `updated`.
2. Work in ID order within the milestone; skip issues whose `blocked_by` isn't `In Review`/`Done`/`Canceled` or whose `waiting_on` isn't empty.
3. Check off acceptance criteria with evidence in the Log: `- YYYY-MM-DD (agent, session <id>): …`.
4. When every criterion is checked: `status: In Review`, remove `claimed_by`/`claimed_at`. Never set `Done`; Tyler does.
5. Blocked on a decision: write the question in the Log, add `Tyler` to `waiting_on`, take the smallest reversible option if work can continue, and say so. Design decisions are Tyler's.

Until the `tickify` CLI exists (M3), edit issue files by hand in format v1: change only the lines you mean to, keep YAML lists in block style, quote wikilinks in YAML, keep the header line in sync. From M3 on, use `tickify`.
