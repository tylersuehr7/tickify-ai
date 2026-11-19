# TickifyAI workspace format, version 1

**Status:** normative. TDP §4.1 summarizes this file; where they differ, this file wins and the TDP is corrected.
Every rule has an ID (`F-n`) that fixtures, tests and lint rules cite.

Conventions: paths are relative to the workspace root and use `/`. Files are UTF-8. **Readers** are lenient
(they accept everything listed under "read"); **writers** (TickifyAI) produce only the canonical form.

---

## 1. Workspace and layout

**F-1 Workspace.** A workspace is a folder whose `README.md` has frontmatter `type: workspace` and an integer
`format`. Optional keys: `title`, `updated`, and `document_statuses` and `document_final_statuses` for the workspace's
Library (F-39; the same defaults as a team's, F-5).

**F-2 Versioning.** This document is format `1`. A reader that supports format *N* opens a workspace with
`format` > *N* read-only and says "update TickifyAI". A folder without a workspace README (F-1) is read-only.
Team READMEs carry the same `format`; a mismatch is a problem.

**F-3 Layout.**

```
README.md                                  type: workspace (F-1)
_Library/**                                the workspace's library: documents in folders (F-37)
<Team>/README.md                           type: team (F-5)
<Team>/_Library/**                         the team's library: its documents, in folders (F-37)
<Team>/Resources/**                        where team documents were kept before; moved into _Library (F-37)
<Team>/Templates/Project.md                the overview a new project's README starts with (F-9)
<Team>/Templates/Issue.md                  the team's issue template: Triage issues, and each new project's (F-9)
<Team>/Templates/Documents/<Name>.md       document templates (F-9)
<Team>/Templates/Recurring/<Name>.md       recurring issues: a schedule and the issue it makes (F-38)
<Team>/Triage/<KEY>-### <Title>.md         issues without a project (F-10)
<Team>/Projects/P-<KEY>-### <Name>/        a project (F-7)
  README.md                                type: project
  Board.base                               Obsidian Bases views (F-32)
  Templates/Issue.md                       the project's issue schema (F-9)
  Milestones/M<n> <Name>.md                milestones (F-27)
  Issues/<KEY>-### <Title>.md              issues (F-11)
  _Library/**                              the project's library: its documents, in folders (F-37)
  Resources/**                             where project documents were kept before; moved into _Library (F-37)
```

**F-4 Ignored paths and attachments.** Readers skip every folder or file whose name starts with `.` (`.obsidian/`,
`.trash/`, `.git/`, `.tickify-tmp-*` from F-35). Any other file that is neither `.md` nor `Board.base` is an
**attachment** (an image, SVG, PDF…): never parsed, but a valid link target (F-30).

**F-5 Team.** A top-level folder whose `README.md` has `type: team` (top-level names that start with `_` are
reserved for TickifyAI, F-37: such a folder is never a team, and a team's name never starts with `_`):

| Key | Type | Required | Default | Notes |
| --- | --- | --- | --- | --- |
| `type` | `team` | yes | | Marks the folder writable |
| `key` | text matching `[A-Z]{2,6}` | yes | | Unique in the workspace |
| `name` | text | yes | | |
| `format` | integer | yes | | Equals the workspace's (F-2) |
| `statuses` | list of text | yes | | Workflow and display order |
| `resolves_blockers` | list of statuses | no | `In Review`, `Done`, `Canceled` | |
| `agent_forbidden_statuses` | list of statuses | no | `Done` | |
| `claim_ttl_hours` | number | no | `8` | |
| `labels` | list of text | no | `[]` | Issue labels |
| `project_statuses` | list of text | no | `Backlog`, `Scoping`, `In Progress`, `Completed`, `Live`, `Canceled` | Project workflow, in order |
| `project_labels` | list of text | no | `[]` | Project labels, apart from issue labels |
| `milestone_statuses` | list of text | no | `Planned`, `In Progress`, `In Review`, `Done` | Milestone workflow, in order (F-27) |
| `document_statuses` | list of text | no | `Draft`, `Rejected`, `Approved` | Document workflow, in order: the team's Library and its projects' Libraries (F-39) |
| `document_final_statuses` | list of `document_statuses` | no | those of `Rejected`, `Approved` it has | Read-only statuses (F-39) |
| `members` | list of text | yes | | The first member is the lead |
| `agents` | list of text | no | `[]` | |
| `updated` | date | no | | |

**F-6 Documents.** Everything under `_Library/`, `<Team>/_Library/`, `<project>/_Library/` (and the older
`<Team>/Resources/` and `<project>/Resources/`, F-37) is a document: indexed for search and link resolution, never parsed as an issue, milestone or README. A document
may have frontmatter; TickifyAI writes `created` and `updated` (dates) in the documents it creates, and sets `updated`
when it edits one that has it. Documents also have a status and a version (F-39, F-40).

**F-7 Project.** A folder `<Team>/Projects/P-<KEY>-### <Name>/` whose `README.md` has `type: project`:

| Key | Type | Required | Notes |
| --- | --- | --- | --- |
| `type` | `project` | yes | |
| `id` | `P-<KEY>-###` | yes | Equals the folder's prefix; never changes; unique in the team |
| `title` | text | yes | The folder name after the ID |
| `team` | team key | yes | Equals the enclosing team's `key` |
| `status` | one of the team's `project_statuses` | yes | |
| `labels` | list of the team's `project_labels` | no | |
| `target_date` | date | no | |
| `repos` | list of paths | no | |
| `updated` | date | no | |

A project has no lead or members: it is the workspace owner's, with agents. A `lead` key written by an older version or another tool is ignored and left as it is.

**F-8 Project contents.** `README.md`, `Board.base`, `Templates/Issue.md`, `Milestones/`, `Issues/` and
`_Library/` (F-37). Any other file in the project folder is a document (F-6).

**F-9 Templates are schema, not notes.** Files under any `Templates/` folder are never parsed as issues or
milestones, and their placeholder text (`YYYY-MM-DD`, `<KEY>-000`, `""`) is not a problem. A project's
`Templates/Issue.md` defines its issue properties: every frontmatter key is a property, and its type is inferred
from the template's value (a list → list, an integer → number, a quoted or plain string → text, empty → text).
An optional `schema:` map in the template's frontmatter overrides a type (`schema: {estimate: number}`); the
`schema` key itself is not a property. The template's body (sections after the frontmatter) is the starting body
of a new issue, except its criteria: those are examples, and a new issue starts with none.
A team's `Templates/Project.md` is the body of each new project's README, and each
`Templates/Documents/<Name>.md` is a starting point for a new document; in both, `{{title}}`, `{{date}}`, `{{team}}`
(and `{{id}}` for projects) are filled in and the first heading becomes the note's title.

**F-10 Triage.** Issues in `<Team>/Triage/` follow every issue rule except: no `milestone`, no `parent`. A team's
statuses may include `Triage` (a new team's list starts with it): an issue created in `Triage/` then starts with
`status: Triage`, and leaves it for `Backlog` when it is moved into a project. A Triage issue starts with priority `0`
(none) unless one is given.

## 2. Issues

**F-11 Filename.** `<ID> <Title>.md`. `<ID>` is `<KEY>-` followed by at least three digits, zero-padded
(`TAI-007`, `TAI-1234`). `<Title>` is the frontmatter `title` with each of `\ / : * ? " < > | # ^ [ ]` replaced
by `-`, runs of whitespace collapsed to one space, trimmed; the whole filename is at most 200 characters.

**F-12 IDs.** An issue ID is unique within its team. Numbers are allocated sequentially across the whole team
(every project's `Issues/` plus `Triage/`), are never reused (even after deletion or cancellation), and never
change when an issue moves within its team. Moving to another team allocates that team's next ID and keeps the
old one in `aliases`.

**F-13 Issue frontmatter.** Projects may add properties through their template (F-9).

| Key | Type | Required | Default | Notes |
| --- | --- | --- | --- | --- |
| `id` | `<KEY>-###` | yes | | Equals the filename prefix |
| `title` | text | yes | | Equals the filename title (after F-11 replacement) and the H1 |
| `type` | `issue` or `epic` | yes | `issue` | `ticket` is read as `issue` (F-36) |
| `status` | one of the team's `statuses` | yes | `Backlog` | |
| `milestone` | `M<n>` of the issue's project | no | | Absent or empty in Triage |
| `priority` | integer 0–4 | yes | `3` | 0 None, 1 Urgent, 2 High, 3 Medium, 4 Low |
| `labels` | list of the team's labels | yes | `[]` | |
| `blocked_by` | list of issue links (F-15) | yes | `[]` | |
| `parent` | issue link to an epic | no | | |
| `waiting_on` | list of members | yes | `[]` | |
| `claimed_by` | `<agent>/<session>` | no | | Only while claimed (F-18) |
| `claimed_at` | ISO 8601 date-time with offset | no | | Only while claimed (F-18) |
| `estimate` | number (days) | no | | |
| `aliases` | list of text | no | | Old IDs after a cross-team move |
| `created`, `updated` | `YYYY-MM-DD` | yes | | |

**F-14 YAML value forms.**
- Writers produce: scalars (`key: value`, quoted only when YAML requires it), block lists (`key:` then
  `  - item`, two-space indent) and empty lists (`key: []`).
- Readers also accept: flow lists (`key: [a, b]`), an empty value (`key:`) as an empty list for list properties,
  and dates YAML reads as dates.
- A wikilink in YAML must be quoted (`- "[[TAI-004 Title]]"`). Unquoted, YAML reads `[[TAI-004 Title]]` as a
  nested list; readers recover the link from that shape and report a problem.

**F-15 Issue links.** `blocked_by` and `parent` hold links to issues in the same team. Readers resolve them by
F-30; if that fails, by issue ID (the link text up to the first space, matched against every issue ID in the
team), and report that Obsidian can't resolve the link. Writers use `[[<ID> <Title>]]` (F-31).

**F-16 Type.** `issue` or `epic`. An epic is the parent of its milestone's issues and has exit criteria
(F-23) and an `## Issues` list (F-26).

**F-17 Status and priority.** `status` must be one of the team's `statuses`. Priority names: 0 None, 1 Urgent,
2 High, 3 Medium, 4 Low; priority 0 sorts last.

**F-18 Claims.** `claimed_by` and `claimed_at` appear together or not at all. A claim is live while
`now - claimed_at < claim_ttl_hours` (F-5); at exactly the TTL it has expired. Leaving `In Progress` removes both
keys.

**F-19 Dates.** `created`, `updated`, `target_date` and Log dates are `YYYY-MM-DD` in local time.

**F-20 Body order.** After the frontmatter: the H1 `# <ID> <Title>`, then (next non-empty line) the header line
(F-21), then `##` sections. Any other text is free prose, kept exactly as written.

**F-21 Header line.** Parts separated by ` · ` (space, U+00B7, space):

| Issue | Header line |
| --- | --- |
| In a milestone, with a parent | `**Milestone:** <milestone link> · **Priority:** <Name> · **Parent:** <issue link>` |
| In a milestone, no parent | `**Milestone:** <milestone link> · **Priority:** <Name>` |
| Epic in a milestone | `**Milestone:** <milestone link> · **Priority:** <Name> · **Epic**` |
| No milestone (Triage, or a project issue not in one) | `**Priority:** <Name>`, then ` · **Parent:** <issue link>` or ` · **Epic**` as above |

The `**Milestone:**` part is there exactly when the issue has a `milestone`; `**Parent:**` exactly when it has a
`parent` (an epic has `**Epic**` instead). The milestone link is written `[[<project path>/Milestones/M<n> <Name>|M<n> <Name>]]` (F-31). A header line that
disagrees with the frontmatter is a problem; the frontmatter is the truth.

**F-22 Sections.** A section is a line starting `## `. Names with meaning (exact, case-sensitive): `Why`, `Scope`,
`Out of scope`, `Docs`, `Acceptance criteria`, `Exit criteria`, `Goal`, `Issues`, `Summary`, `Log`. Other
sections are free prose.

**F-23 Criteria.** A criterion is a top-level line starting `- [ ] ` (open) or `- [x] ` (checked; `- [X] ` is read
as checked) inside `## Acceptance criteria` (issues) or `## Exit criteria` (epics, milestones). Indented lines
below a criterion belong to it. Other lines in the section are ignored.

**F-24 Log.** Lines inside `## Log` that start with `- ` are Log lines and must match

```
^- (\d{4}-\d{2}-\d{2})(?: \(([^,)]+)(?:, session ([^)]+))?\))?: (.*)$
```

The optional author is a member, an agent or the word `agent` (any team's: issues move between teams); a line
without one is by the team's lead (the first member). Anything else in the parentheses is read as an author too, so
lint warns about an author that is none of these (`log-author-unknown`): a note such as "merge pass" goes after the
colon. Tools only ever append Log lines.

**F-25 Fenced code.** Lines between ```` ``` ```` or `~~~` fences are opaque: no sections, criteria, Log lines or
header line are read inside them.

**F-26 Epics.** An epic has `## Goal`, `## Exit criteria` and `## Issues`, a numbered list of links to its
children.

## 3. Milestones

**F-27 Milestone notes.** `<project>/Milestones/M<n> <Name>.md`:

| Key | Type | Required | Notes |
| --- | --- | --- | --- |
| `id` | `M<n>` | yes | Equals the filename prefix; unique in the project |
| `title` | text | yes | `M<n> <Name>` |
| `status` | one of the team's `milestone_statuses` (F-5) | yes | |
| `target_date` | date | no | |
| `updated` | date | no | |

**F-28 Milestone body.** `## Goal`, `## Exit criteria` (criteria, F-23), `## Out of scope`, `## Issues` (the embed
`![[<project path>/Board.base#M<n>]]`), `## Summary`. A free line under the H1 (such as
`**Project:** … · **Epic:** …`) is prose.

## 4. Links

**F-29 Syntax.** `[[target]]`, `[[target#heading]]`, `[[target#^block]]`, `[[target|alias]]` and the embed form
`![[…]]`. Inside a Markdown table the pipe is written `\|`. Links inside inline code or fenced code (F-25) are
not links.

**F-30 Resolution** (Obsidian's order). The target, without `#…`, resolves to:
1. the file at that exact workspace path, with or without `.md`;
2. otherwise the only file whose path ends with it (a bare name matches the file name without `.md`; a partial
   path such as `Notes/Plan` matches the end of a path);
3. otherwise the only note whose `aliases` contains it;
4. otherwise, the same three steps compared case-insensitively, reported as a problem when that resolves;
5. otherwise `Ambiguous` (more than one candidate, listed) or `Unresolved`.

**F-31 Writing links.** Writers use the full path with an alias for READMEs, `Board.base` and milestones
(`[[TickifyAI/Projects/P-TAI-001 MVP/Milestones/M1 Name|M1 Name]]`), because those names repeat across
projects, and `[[<ID> <Title>]]` for issues, whose filenames are unique (F-11, F-12).

## 5. Board.base

**F-32 Boards.** One `Board.base` per project (Obsidian Bases YAML). TickifyAI v1 reads only the view names and
the folder of the board's own filter (`file.inFolder("<project path>/Issues")`); it adds a view `M<n>` for a new
milestone, after the other views, and never removes, reorders or edits a view it didn't create. Lint warns when a
milestone has no view (`board-view-missing`: its `## Issues` embed shows nothing) and when the filter's folder is
outside the project (`board-folder-stale`: the project folder was renamed by hand); the fix for both adds the
missing views and points the filter at the project's `Issues/`.

## 6. Writing

**F-33 Minimal writes.** A write changes only the lines its edit requires. Key order, comments, blank lines,
untouched lines, line endings (LF or CRLF, as found) and the presence or absence of a final newline stay as they
were.

**F-34 Updated.** Every TickifyAI edit to an issue sets `updated` to the current local date. Not stamped: edits made
outside TickifyAI, and links rewritten in other notes because an issue was renamed or moved (FI-4); those notes
weren't edited, only kept pointing at the right file.

**F-35 Atomic writes.** Writers write `.tickify-tmp-<filename>…` in the same folder, then rename it over the
original. TickifyAI writers hold an advisory lock on `<workspace>/.tickify-lock` around the final check and rename, so
they never interleave. Readers ignore leftover temp files and the lock file (F-4).

**F-37 Libraries.** `_Library/` holds the workspace's own documents, each team's `<Team>/_Library/` the team's, and
each project's `<project>/_Library/` the project's, in folders of any depth the owner makes. Every Markdown file in a library is a document (F-6), whatever its name
(`README.md` and `Templates/` included); a folder in one exists even when empty. Documents and folders move between
libraries freely. Deleting a document or folder from TickifyAI moves it to `.trash/` (ignored by F-4, and Obsidian's
own trash), named `<YYYY-MM-DD HHMMSS> <name>`, so it can be put back. Teams' and projects' documents used to be
kept in their `Resources/`: those are still their documents, but lint warns about them (`team-resources`,
`project-resources`), and the fix moves everything there into the Library (folders and all, links following;
refused when the Library already has something of the same name). New documents are never made there.

**F-38 Recurring issues.** Each `<Team>/Templates/Recurring/<Name>.md` makes a new issue on a schedule. Its
frontmatter has `recurs` (required), and optionally `project` (a project of the team; absent: the team's Triage),
`title` (default: `<Name>`), `starts` (`YYYY-MM-DD`; default: its `created`) and `last_created` (written by tools);
every other key is a property of the new issue (`priority`, `labels`, `milestone`, …). Its body, criteria included,
is the new issue's body. `recurs` is one of, in any letter case: `daily`, `weekdays`, `every <n> days`,
`weekly on <day>[, <day>…]`, `every <n> weeks on <day>[, …]`, `monthly on the <nth|last>`,
`every <n> months on the <nth|last>`, where a day is `Mon` or `Monday`; "every n" counts from `starts`, and a day
past a month's end falls on its last day. A template is due on the latest scheduled day that is on or before today,
not before `starts`, and after `last_created`: it makes one issue titled `<title> <YYYY-MM-DD>` for that day (missed
days make no more), and sets `last_created` to the day in the same write, so a second tool finds nothing due.

**F-39 Document statuses.** A document (F-6) has a `status`, one of its workflow's statuses: inside a team's folder
(its Library, its projects') the team's `document_statuses` (F-5), in the workspace's Library the workspace
README's (F-1); one without the key is in the first. A new one starts in the first, written
`status: <first>` and `version: "1.0"` before `created`. A status in `document_final_statuses` is **final**: the document is read-only
(writers refuse to change its body), though it can still be renamed, moved to the trash, or given another status.
The first status is never final. Agents never set a final status, nor change one: a person approves, rejects and
reopens. A `status` its workflow doesn't have is a problem (`document-status-unknown`).

**F-40 Document versions.** A document's `version` is `<major>.<minor>`, always quoted (`"1.10"` is not
`1.1`); one without the key is `"1.0"`. Only a new version changes it: the latest version of a document, once final,
gets a minor (`1.3` → `1.4`) or major (`1.3` → `2.0`) revision. The latest version always has the plain file name:
the one it replaces is renamed `<name> <version>.md`, its text unchanged, and links to it are rewritten to follow it
(so they still cite what they cited; links through its `aliases` follow it anyway). The new version takes the plain
name: the same text, in the first status, with the next `version`, today's `created` and `updated`, no `aliases`, and
`supersedes: "[[<path of the one before>|<its name>]]"`. A document something supersedes is **superseded**: its
status no longer changes. Nothing is written to it to say so; it is found from `supersedes`. A `version` that doesn't
read is a problem (`version-invalid`), as are two documents that supersede the same one (`supersedes-twice`).

## 7. Compatibility

**F-36 OU812 aliases (read only).** `type: ticket` is read as `type: issue`, and `## Tickets` as `## Issues`.
Writers never produce either.
