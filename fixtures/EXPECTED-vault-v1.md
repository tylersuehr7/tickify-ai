# EXPECTED — hand-computed answers for vault-v1

Tests compare against this file. **NOW = `2026-11-10T12:00:00-05:00`.** Worked out by hand from the notes (TAI-019).

## Counts

| What | Count | Which |
| --- | --- | --- |
| Teams | 2 | Orbit (`ORB`, claim TTL 8 h), Harbor (`HAR`, claim TTL 4 h, F-5 defaults for `resolves_blockers` and `agent_forbidden_statuses`) |
| Projects | 3 | P-ORB-001 Engine (13 issues), P-ORB-002 Docs (4), P-HAR-001 Portal (10) |
| Triage issues | 2 | ORB-018, ORB-019 (Harbor has no `Triage/` folder) |
| Issues | 29 | ORB-001…ORB-019, HAR-001…HAR-010 |
| Epics | 5 | ORB-001, ORB-010, ORB-014, HAR-001, HAR-006 |
| Milestones | 5 | Engine M0, M1; Docs M1; Portal M1, M2 |
| READMEs | 6 | workspace, 2 teams, 3 projects |
| Documents (F-6) | 2 | `Orbit/Resources/Vision.md`, `…/P-ORB-001 Engine/Resources/Design.md` |
| Typed + document notes | 42 | 29 + 5 + 6 + 2 |
| Templates (schema, F-9) | 3 | one per project; not notes |
| Boards | 3 | one `Board.base` per project |
| Ignored (F-4) | 2 | `.obsidian/app.json`, `.tickify-tmp-ORB-002 Repo skeleton.md` |
| Attachments (F-4) | 1 | `notes.txt`: listed and linkable, never parsed |

## Relationships

`blocks` (inverse of `blocked_by`):

| Issue | Blocks |
| --- | --- |
| ORB-001 | ORB-010 |
| ORB-002 | ORB-003, ORB-007, ORB-013 |
| ORB-003 | ORB-004, ORB-007, ORB-016 (cross-project, same team) |
| ORB-004 | ORB-006 |
| ORB-011 | ORB-012 |
| ORB-015 | ORB-016 |
| HAR-001 | HAR-006 |
| HAR-002 | HAR-003 |
| HAR-003 | HAR-004 |
| HAR-004 | HAR-005 |

Epic children (`parent`): ORB-001 → ORB-002…ORB-009 (8); ORB-010 → ORB-011, ORB-012, ORB-013; ORB-014 → ORB-015,
ORB-016, ORB-017; HAR-001 → HAR-002…HAR-005; HAR-006 → HAR-007, HAR-008, HAR-010. HAR-009 has no parent.

## Claims at NOW

| Issue | Claimed at | Age | TTL | Live? |
| --- | --- | --- | --- | --- |
| ORB-004 | 2026-11-10 09:00 −05:00 | 3 h | 8 h | live |
| ORB-015 | 2026-11-10 10:30 −05:00 | 1.5 h | 8 h | live |
| ORB-011 | 2026-11-09 12:00 −05:00 | 24 h | 8 h | expired |
| HAR-004 | 2026-11-10 07:00 −05:00 | 5 h | 4 h | expired |

## Ready at NOW

Ready (Todo, no live claim, empty `waiting_on`, every blocker in `resolves_blockers`): **ORB-007, ORB-011, ORB-013,
ORB-019, HAR-004, HAR-007, HAR-008.**

Not ready: ORB-004 (live claim), ORB-005 (waiting on Tyler), ORB-006 (blocker ORB-004 is Todo), ORB-012 (blocker
ORB-011 is Todo), ORB-016 (blocker ORB-015 is In Progress), ORB-017 (waiting on Sam), HAR-005 (blocker HAR-004 is
Todo). Every other issue isn't Todo.

## `next` at NOW

| Project | Milestone | Answer | Why |
| --- | --- | --- | --- |
| P-ORB-001 | M0 | **ORB-007** | 002 Done, 003 In Review, 004 claim live, 005 waiting on Tyler, 006 blocked by 004 (Todo); 007's blockers 003 (In Review) and 002 (Done) are resolved |
| P-ORB-001 | M1 | **ORB-011** | 010 is the epic (never returned); 011's claim is 24 h old with an 8 h TTL, so it is free; no blockers |
| P-ORB-001 | — | **ORB-007** | milestones in order: M0 has a ready issue |
| P-ORB-002 | M1 | **null** | 014 epic, 015 In Progress, 016 blocked by 015, 017 waiting on Sam |
| P-ORB-002 | — | **null** | its only milestone has none |
| P-HAR-001 | M1 | **HAR-004** | 002 Done, 003 In Review; 004's claim is 5 h old with Harbor's 4 h TTL, so it is free; blocker 003 resolved |
| P-HAR-001 | M2 | **HAR-007** | ID order, not priority: HAR-008 is Urgent but comes after HAR-007 (High) |
| P-HAR-001 | — | **HAR-004** | M1 before M2 |

## Allocation

Next free issue IDs: **ORB-021** (ORB-020 is taken: it lives on as an alias of HAR-009, F-12) and **HAR-011**.
Next project IDs: **P-ORB-003**, **P-HAR-002**.

## Links (`Design.md`)

| Link | Resolves to | Rule |
| --- | --- | --- |
| `[[ORB-003 Parse frontmatter]]` | `Orbit/Projects/P-ORB-001 Engine/Issues/ORB-003 Parse frontmatter.md` | F-30 step 2 |
| `[[ORB-012 Body writer- sections and criteria]]` | the ORB-012 file (title has `:`, F-11) | F-30 step 2 |
| `[[Orbit/Projects/P-ORB-001 Engine/README\|Engine README]]` | that README | F-30 step 1, F-31 |
| `[[Vision#Goals]]` | `Orbit/Resources/Vision.md`, heading `Goals` | F-30 step 2 |
| `[[North Star]]` | `Orbit/Resources/Vision.md` (via `aliases`) | F-30 step 3 |
| `[[ORB-020]]` | HAR-009 (via `aliases`) | F-30 step 3, F-12 |
| `![[…/Board.base#M0]]` | the Engine board | F-29 embed |
| the table link with `\|` | the Engine README | F-29 |
| `` `[[Not a link]]` `` | not a link (inline code) | F-29 |

## Lint at NOW

Exactly **two** problems, both deliberate (they exist to test `next`): a stale claim on **ORB-011** and on **HAR-004**.
Nothing else: `type: ticket` (HAR-010) and `## Tickets` (HAR-006) are valid aliases (F-36), the flow list in
HAR-003 and `[X]` in HAR-002 are valid reads (F-14, F-23), and ORB-013's CRLF without a final newline is valid (F-33).

## Templates (F-9)

P-HAR-001's template adds `risk` (text) and `reviewers` (list), and its `schema:` makes `estimate` a number; `schema`
itself is not a property. P-ORB-001's adds `tdp_ids` (list). P-ORB-002's adds nothing.
