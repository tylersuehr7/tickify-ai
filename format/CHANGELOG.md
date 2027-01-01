# TickifyAI workspace format: changes between versions

Each version's rules are complete in its own file (`v1.md`, `v2.md`). This file says what changed from one to the
next, why, and how a workspace is converted. Rule IDs (`F-n`) are per version: `v1 F-11` and `v2 F-11` are
different rules.

| Version | File | Status |
| --- | --- | --- |
| 1 | `v1.md` | Superseded: opened read-only, with an offer to convert |
| 2 | `v2.md` | Normative: what TickifyAI reads and writes |

---

## Version 2, additions

Added to version 2 without a new `format` number: every workspace written before them is still valid, and nothing
needs converting.

- **Issues in no pod** (F-10): the workspace has issues of its own, `Issues/NOPOD-###.md` at the root, so a
  workspace needs no pod to have issues. Their statuses and labels are the workspace README's (F-1), with a new
  pod's defaults. `NOPOD` is no longer a valid pod ID (F-5, `pod-id-reserved`). Only a file named like an issue ID
  is an issue there (F-3): a note that was in a root `Issues/` folder before is not read as a broken issue, only
  reported as `file-misplaced`, a warning.
- **Blockers across pods** (F-15): `blocked_by` can name any issue of the workspace. `parent` stays within the
  project (`parent-other-pod`).
- **Moving to another pod** (F-12) says what happens to what the new pod lacks: the status becomes `Triage`
  (and a claim goes with it, F-18), unknown labels are removed. An epic with issues stays where it is.
- New lint: `issue-id-other-pod` (a warning): an issue whose ID does not start with the ID of the pod its file is
  in (F-11).
- The guide for agents (F-39) is version 2: it says all of the above.

## Version 1 → 2

### Why

Version 1 was shaped to read well in Obsidian beside TickifyAI: titles in file names, links that show titles, a
`Board.base` per project. That cost a rename and a sweep of link rewrites whenever a title changed, and a set of
rules to keep file names, headings and links in step. Version 2 is shaped for TickifyAI alone. **A file's path is
its identity**: paths are IDs without spaces, names live in frontmatter, and a rename edits one file. The files
stay plain Markdown that any tool can open.

Version 2 also drops customization that went unused: templates and issue properties per team and per project.

### What changed

| | Version 1 | Version 2 |
| --- | --- | --- |
| The unit of work | Team, a top-level folder named for it (`type: team`, `key`) | **Pod**, `Pods/<PodID>/` (`type: pod`, `id`) |
| Project folder | `P-<KEY>-### <Name>/` | `P-<PodID>-###/` |
| Project README | `team` | `pod` |
| Issue file | `<ID> <Title>.md` | `<ID>.md` |
| Milestone file | `M<n> <Name>.md` | `<ProjectID>-M<n>.md` |
| Milestone frontmatter | `title: M<n> <Name>`, `status` | `title: <Name>`, plus `project`; no `status` |
| Milestone status | one of the team's `milestone_statuses`, set by hand | follows from its issues: Planned, In Progress, Done, Canceled |
| Milestone body | Goal, Exit criteria, Out of scope, Issues (the board embed), Summary | Description, Additional notes |
| Issues without a project | `<Team>/Triage/`; no `parent` | `Pods/<PodID>/Issues/`; `parent` allowed |
| Triage | the issues in `<Team>/Triage/`, whatever their status | the issues whose `status` is `Triage`, in a project or not |
| Required statuses | none (`Triage` optional) | every pod has `Triage`, `Done`, `Canceled`; not removable |
| Moving an issue into a project | a `Triage` status becomes `Backlog` | the status is kept |
| Libraries | `_Library/` at workspace, team and project level | `Library/` at the same three levels |
| `Resources/` folders | read as documents, with a lint warning | not read |
| Loose Markdown in a project folder | a document | a problem (`file-misplaced`) |
| Templates | `<Team>/Templates/` and `<project>/Templates/` | one `.templates/` at the workspace root |
| Issue properties | per project (its `Templates/Issue.md`) | one set for the workspace |
| Media | any non-Markdown file, anywhere | only in `Media/`, one folder for the workspace |
| Guide for agents | none | `AGENTS.md` at the root: a block TickifyAI writes, then the owner's own rules |
| Epics | Goal, Exit criteria (criteria), Issues | Goal and Issues; no criteria: an epic is finished when its issues are |
| Issue sections | Why, Scope, Out of scope, Acceptance criteria, Log | Description and Log; Scope, Out of scope, Docs, Acceptance criteria, Findings and Open questions are optional |
| People | named: `waiting_on` lists members; a Log line by a member carries their name | `Human`, whoever it is: `waiting_on` is `Human` or empty; a Log line by a person is `(Human)` |
| `created`, `updated` | dates | date-times with the local offset; a date alone still reads |
| Log lines | `- YYYY-MM-DD (author): text` | `- YYYY-MM-DD HH:MM (author): text`; the time is optional when read |
| Issue links | `[[<ID> <Title>]]` | `[[<ID>]]` |
| Milestone links | `[[<project path>/Milestones/M<n> <Name>\|M<n> <Name>]]` | `[[<ProjectID>-M<n>\|M<n>]]` |
| `Board.base` | one per project (Obsidian Bases) | removed |
| Recurring issues | `<Team>/Templates/Recurring/` | removed |
| `type: ticket`, `## Tickets` (read-only aliases) | read | removed |
| Ignored paths | everything starting with `.` | the same, except `.templates/` at the root |

### Rules

Removed from version 1: F-9's per-project schema, F-32 (boards), F-36 (ticket aliases), F-38 (recurring issues),
and the `Resources/` parts of F-6 and F-37.

Renumbered (v1 → v2): documents F-6 → F-32, libraries F-37 → F-33, document statuses F-39 → F-34, document
versions F-40 → F-35, minimal writes F-33 → F-36, updated F-34 → F-37, atomic writes F-35 → F-38, templates
F-9 → F-8, Triage F-10 → F-10 (pod issues), project F-7 → F-6, project contents F-8 → F-7. New: F-9 (media).
F-11 to F-31 keep their numbers and subjects.

### Lint

- Gone: `filename-mismatch`, `team-resources`, `project-resources`, `board-view-missing`, `board-folder-stale`.
- Kept under its old name: `triage-milestone` (an issue outside a project that has a `milestone`).
- New: `id-mismatch` (an `id` that differs from its file name), `file-misplaced`, `media-unused`, `media-outside`,
  `status-required-missing`.

### What goes away in TickifyAI

Every write that renamed a file or rewrote links because a title changed; title sanitizing for file names; the
board reader, the view added for each new milestone and the board repair; recurring issues in the core, the CLI
and the app; per-team and per-project templates and the project issue schema.

### Converting a version 1 workspace

One command (`tickify migrate`, and a button in the app), run on a copy first, undoable as one step:

1. Each team folder `<Name>/` becomes `Pods/<KEY>/`; its README gets `type: pod` and `id` (from `key`), and keeps
   `name`.
2. Anything in a `Resources/` folder moves into that team's or project's library; then every `_Library/` becomes
   `Library/` where it is. Loose Markdown files in a project folder move into its `Library/`.
3. Each project folder loses its name and its README's `team` becomes `pod`; `Triage/` becomes `Issues/`; issue
   and milestone files are renamed to their IDs; milestone `title`s lose their `M<n> ` prefix and gain `project`.
   Milestones lose `status` (and pods `milestone_statuses`); `## Goal` becomes `## Description` and `## Summary`
   `## Additional notes`; `## Exit criteria` and `## Out of scope` are removed, what a person wrote in them kept
   under Additional notes.
   Each pod's `statuses` gain whichever of `Triage`, `Done` and `Canceled` they lack. An issue in `Backlog` in the
   `Triage/` of a team with no `Triage` status gets `status: Triage`, so it is still in Triage. Any other issue in
   `Triage/` keeps its status and is no longer in Triage; the report lists both.
4. Templates become one `.templates/`: issue properties from every team's and project's `Issue.md` are merged
   into one (a property two templates type differently is reported, and the conversion stops); `Documents/`
   templates are merged by name, a clash keeping both with the pod's ID added; the `Project.md` and issue body
   of the first team (by ID) are kept, and the other teams' move to `.trash/` and are listed in the report.
5. Every non-Markdown file a note shows moves to `Media/`, renamed where two share a name.
   In issues and the issue template `## Why` becomes `## Description`; a `waiting_on` that names anyone becomes
   `Human`; a Log line by a member becomes `(Human)`. Dates are left as they are: times start with the next edit.
   An epic's `## Exit criteria` is removed: criteria that only link to its own issues are dropped, every other
   line is kept as a plain list item at the end of its `## Goal`.
6. Every `Board.base` and every recurring template moves to `.trash/`; each milestone's `## Issues` section is
   removed when it holds only the board embed. `type: ticket` becomes `type: issue`, and `## Tickets`
   `## Issues`.
7. Every link is rewritten to its version 2 form (v2 F-31).
8. `AGENTS.md` is added (v2 F-39); one that is there already keeps its text, below the block.
9. `format: 2` is written last, so an interrupted conversion is still a version 1 workspace.
