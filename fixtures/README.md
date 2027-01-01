# fixtures/

- `vault-v1/` — a hand-designed, valid format v1 workspace (TAI-019). Its answers are in `EXPECTED-vault-v1.md`
  (beside it, so the file isn't part of the workspace). Never edit one without the other.
- `vault-v2/` — `vault-v1` converted to format 2 by `migrateV1ToV2` (`tickify migrate`), with what the conversion
  reported in `vault-v2-report.txt`. Generated: `UPDATE_GOLDENS=1 dart test test/migrate_test.dart` in `tickify_core`
  rewrites both. Never edit it by hand.
- `lint/<code>/{pass,fail}/` — one mini-workspace per lint rule (TAI-026), with what `fail` must report in
  `expected.txt`; `lint/_base/` is the valid workspace each starts from.

The table below is for `vault-v1` and version 1's rule numbers; `vault-v2` holds the same notes in the version 2
layout (`format/CHANGELOG.md` maps the rule numbers).

## Where each format/v1.md rule appears in vault-v1

| Rule | Fixture | Notes |
| --- | --- | --- |
| F-1 | `README.md` | `type: workspace`, `format: 1` |
| F-2 | `README.md`, `Orbit/README.md`, `Harbor/README.md` | formats agree; the read-only cases are built in tests (TAI-024) |
| F-3 | the whole tree | |
| F-4 | `.obsidian/app.json`, `…/Issues/.tickify-tmp-ORB-002 Repo skeleton.md` (skipped); `notes.txt` (attachment) | |
| F-5 | `Orbit/README.md` (every key), `Harbor/README.md` (defaults, TTL 4) | |
| F-6 | `Orbit/_Library/Vision.md`, `…/P-ORB-001 Engine/_Library/Design.md` | documents |
| F-7 | the three project READMEs | |
| F-8 | each project folder | |
| F-9 | the three `Templates/Issue.md`; P-HAR-001's has `schema:` and extra properties | placeholders aren't problems |
| F-10 | `Orbit/Triage/ORB-018…`, `ORB-019…` | no milestone, no parent |
| F-11 | `ORB-012 Body writer- sections and criteria.md`, `ORB-019 Idea- dark theme.md` | `:` replaced |
| F-12 | HAR-009 (`aliases: [ORB-020]`) | next free ORB is ORB-021 |
| F-13 | every issue; `estimate` on ORB-002, HAR-002 | |
| F-14 | HAR-003 (flow list); every quoted link | |
| F-15 | every `blocked_by` and `parent`; ORB-016 → ORB-003 crosses projects | |
| F-16 | five epics | |
| F-17 | statuses: all six used; priorities 0 (ORB-019) to 4 (ORB-008, HAR-009) | |
| F-18 | ORB-004, ORB-015 (live), ORB-011, HAR-004 (expired) | |
| F-19 | every `created`, `updated`, Log line | |
| F-20 | ORB-007 (prose between header line and sections) | |
| F-21 | with parent (most), no parent (HAR-009), epic (ORB-001), Triage (ORB-018) | |
| F-22 | every issue; ORB-007 has an extra `## Notes` section | |
| F-23 | ORB-003 (indented continuation), HAR-002 (`[X]`) | |
| F-24 | lead (bare), member `(Sam)` and agents with sessions in ORB-015; `(codex, session …)` in HAR-002 | |
| F-25 | ORB-007 (```` ``` ```` and `~~~` fences with fake sections, criteria, Log lines) | |
| F-26 | ORB-001, ORB-010, ORB-014, HAR-001, HAR-006 | |
| F-27 | five milestone notes | |
| F-28 | each milestone note (embed, a `**Project:**` prose line) | |
| F-29 | `Design.md` (heading, alias, embed, `\|` in a table, inline code) | |
| F-30 | `Design.md` (steps 1–3); step 4 and ambiguity are built in tests (TAI-023) | |
| F-31 | every header line (full-path milestone links), every issue link | |
| F-32 | the three `Board.base` files with `M<n>` views | |
| F-33 | ORB-013 (CRLF, no final newline) | readers keep both; writes are M2 |
| F-34 | every issue's `updated` | stamping is proved by M2 goldens |
| F-35 | the leftover `.tickify-tmp-` file | ignored |
| F-36 | HAR-010 (`type: ticket`), HAR-006 (`## Tickets`) | read-only aliases |
