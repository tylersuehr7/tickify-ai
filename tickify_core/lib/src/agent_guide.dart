/// The workspace's guide for agents (format/v2.md F-39): `AGENTS.md` at the root, with a block TickifyAI writes and
/// keeps current, and whatever the owner adds below it.
library;

/// Where the guide is.
const agentGuidePath = 'AGENTS.md';

/// The version of the block [agentGuideBlock] writes. Raised when the block says something new, so lint can tell a
/// workspace whose guide is older (`agent-guide-outdated`).
const agentGuideVersion = 2;

const _end = '<!-- /tickify:guide -->';
final _begin = RegExp(r'<!-- tickify:guide v(\d+)[^>]*-->');

/// The version of the block in [text], or null when it has none.
int? agentGuideVersionIn(String text) {
  final m = _begin.firstMatch(text);
  return m == null ? null : int.parse(m[1]!);
}

/// [existing] (the text of `AGENTS.md`, null when there is none) with the current block: in place of the block it
/// has; above everything else in a file that has none; with a section for the owner's own rules in a new file.
/// Nothing outside the block is changed.
String withAgentGuide(String? existing) {
  final block = agentGuideBlock();
  if (existing == null || existing.trim().isEmpty) return '$block\n\n$_houseRules';
  final start = _begin.firstMatch(existing);
  final end = existing.indexOf(_end);
  if (start != null && end > start.start) {
    return existing.replaceRange(start.start, end + _end.length, block);
  }
  final eol = existing.contains('\r\n') ? '\r\n' : '\n';
  return '${eol == '\n' ? block : block.replaceAll('\n', eol)}$eol$eol$existing';
}

const _houseRules = '''
## House rules

Yours to write: TickifyAI never changes anything outside the block above. What agents can't work out from the
files goes here, for example:

- what your phrases mean ("pull in this issue": read it, or do the work?)
- where each product's code lives, and how to run it
- who owns what, and who to ask
''';

/// The block TickifyAI writes in `AGENTS.md`, from its opening marker to its closing one: what an agent needs to
/// work in a workspace without guessing. It says nothing about any one workspace, so it only changes with
/// [agentGuideVersion].
String agentGuideBlock() =>
    '''<!-- tickify:guide v$agentGuideVersion: written by TickifyAI and replaced when it changes. Write your own rules below the closing marker. -->
# Working in this workspace

This folder is a TickifyAI workspace: issues, projects and documents kept as Markdown files. A person works in it
with the TickifyAI app, and agents with the `tickify` command. Both write the same files, at any time.

## The rules that matter

1. **Change issues with `tickify`, not by editing their files.** It gives out IDs, keeps the copies of a title
   and a priority in step, stamps `updated`, writes under the workspace lock and refuses what a pod's rules
   forbid. Run it from anywhere inside the workspace, or pass `--workspace <folder>`.
2. **Say who you are**, once per session: `export TICKIFY_AGENT=<your name> TICKIFY_SESSION=<a session id>`.
   Your Log lines and claims carry both. `tickify info` shows who you act as.
3. **Files change under you.** Read a file again right before you edit it by hand; never write back a copy you
   read earlier. `tickify` checks this for you and exits 4 when someone else changed the same thing.
4. **Leave these alone:** `.tickify-lock`, `.tickify-tmp-*`, `.trash/`, and every file's name and place. A path
   is an identity here: nothing is renamed or moved by hand.
5. **A person decides.** Agents never set `Done` (or any status in a pod's `agent_forbidden_statuses`), never
   approve or reject a document, and don't change a pod's settings. When the work needs a decision, ask (below).
6. **Finish clean:** `tickify lint` reports no problems before you stop (`tickify lint --fix` applies the fixes
   that have one right answer).

## Where things are

```
README.md                                  the workspace
AGENTS.md                                  this guide
Library/                                   the workspace's documents
Issues/NOPOD-###.md                        the issues that are in no pod
Pods/<POD>/README.md                       a pod: its statuses, labels and rules, in the frontmatter
Pods/<POD>/Library/                        the pod's documents
Pods/<POD>/Issues/<POD>-###.md             the pod's issues that are in no project
Pods/<POD>/Projects/P-<POD>-###/README.md  a project (its `repos` say where its code is)
Pods/<POD>/Projects/P-<POD>-###/Library/   the project's documents
Pods/<POD>/Projects/P-<POD>-###/Milestones/P-<POD>-###-M<n>.md
Pods/<POD>/Projects/P-<POD>-###/Issues/<POD>-###.md
```

Triage is a status, not a folder: an issue nobody has looked at yet has `status: Triage`. An epic
(`type: epic`) is the parent of other issues; it has no criteria and is finished when its issues are.

An issue's ID says which pod it is in, so it changes when the issue moves to another pod (`ORB-008` becomes
`HAR-011`). The old ID is kept: links to it, and `tickify` commands given it, still find the issue. Use the ID
`tickify show` gives you.

## Working an issue

1. **Find one:** `tickify list --ready` (add `--pod`, `--project`, `--milestone`), or
   `tickify next --project <P-ID> --claim` (or `--pod <POD>`) for the first ready one in work order. Ready
   means `Todo`, unclaimed, not waiting on a person, and not blocked.
2. **Read it:** `tickify show <ID>`. Criteria are numbered; the Log says what earlier sessions did.
3. **Claim it:** `tickify claim <ID>`, then `tickify set <ID> status "In Progress"`. A claim tells other agents
   to keep off. It lapses after the pod's `claim_ttl_hours` and is removed when the issue leaves `In Progress`;
   `tickify release <ID>` gives it up.
4. **Do the work.** Tick a criterion when you have evidence it is met: `tickify check <ID> <n>`. Ticking is
   yours to do; a person checks the result in review.
5. **Log it:** `tickify log <ID> "<what changed, the numbers, what is left>"`, at least once per session.
6. **Hand it over:** `tickify set <ID> status "In Review"`. This is refused while a criterion is open. A person
   moves it on to `Done`.

Blocked on a decision: `tickify log <ID> "<the question>"`, then `tickify set <ID> waiting_on +Human`. Take the
smallest reversible option if the work can go on, and say so in the Log.

## Making issues

`tickify new "<title>" --pod <POD>` makes one in no project: it starts in `Triage` with no priority, for a
person to sort. `tickify new "<title>" --project <P-ID> [--milestone M<n>] [--parent <epic ID>]
[--priority <n>] [--label <label>]` makes one in a project: it starts in `Backlog` at priority 3.
`tickify new "<title>"` alone makes one in no pod at all (`NOPOD-###`, in the workspace's `Issues/`), for work
that belongs to no pod: use it only when nothing fits better. Never choose an ID or write the file yourself:
`tickify` allocates the next number under the lock.

Priorities: 0 None, 1 Urgent, 2 High, 3 Medium, 4 Low.

## Changing an issue

| To | Run |
| --- | --- |
| Set a property | `tickify set <ID> <key> <value>` (`null` empties it) |
| Add to or take from a list | `tickify set <ID> labels +<label>`, `tickify set <ID> blocked_by -<ID>` |
| Write a section | `tickify section <ID> "<Section>" "<text>"`, or `--file <path>` |
| Add a criterion | `tickify add-criterion <ID> "<text>"` |
| Move it | `tickify move <ID> --project <P-ID> [--milestone M<n>]`, `--triage` to take it out of its project, `--pod <POD>` or `--no-pod` to change its pod (it gets a new ID) |

Every command takes `--dry-run` (shows the diff, writes nothing) and `--json`. Exit codes: 0 done, 1 bad
arguments, 2 not found, 3 refused by a rule, 4 someone else changed it, 5 no workspace or not writable.

## Where the work goes

- **In the issue**, when it is short. `## Description` says what the issue is and why. The optional sections,
  in this order: `Scope`, `Out of scope`, `Docs`, `Acceptance criteria`, `Findings` (what research turned up),
  `Open questions` (what you found and nobody has decided). `tickify section` adds one when it is first written.
- **In a document**, when it is long: `tickify doc new "<title>" --project <P-ID>` (or `--pod <POD>`, or
  `--library` for the workspace's). It starts as a `Draft`; a person approves or rejects it. Link to it from the
  issue with its name in double square brackets.
- **Relations:** `blocked_by` (this can't start until that is resolved; the blocker can be in any pod),
  `parent` (its epic, in the same project), and `waiting_on: Human` (a person has to answer). Anything looser is
  a link in the issue's text.

## If you edit a file by hand

Prose is yours to edit: a section's text, a document's body. Keep to this, then run `tickify lint <path>`:

- The frontmatter is the truth. The H1 (`# <ID> <title>`) and the header line under it (`**Priority:** …`)
  repeat it; `tickify lint --fix` puts them back in step if you changed one and not the other.
- Sections are `## ` headings with exactly these names. `## Log` is only ever appended to, one line per entry:
  `- YYYY-MM-DD HH:MM (<agent>, session <id>): <text>`.
- Links are written with the ID alone, in double square brackets: an issue's ID, never its title.
- Dates and times are local: `updated: 2026-11-19T14:32:05-05:00`.

## The rules of each pod

A pod's `README.md` frontmatter says what applies there: `statuses` (its workflow, in order),
`agent_forbidden_statuses` (what only a person sets), `resolves_blockers` (the statuses that unblock what waits
on an issue), `claim_ttl_hours`, `labels`, and the statuses of its documents. Read it before you work in a pod. The issues
in no pod follow the workspace's `README.md` in the same way; what it leaves out is a new pod's defaults.
$_end''';
