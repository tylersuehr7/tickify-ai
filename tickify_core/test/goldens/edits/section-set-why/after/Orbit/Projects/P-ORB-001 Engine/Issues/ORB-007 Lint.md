---
id: ORB-007
title: "Lint"
type: issue
status: Todo
milestone: M0
priority: 3
labels:
  - core
blocked_by:
  - "[[ORB-003 Parse frontmatter]]"
  - "[[ORB-002 Repo skeleton]]"
parent: "[[ORB-001 Foundations]]"
waiting_on: []
tdp_ids: []
estimate:
created: 2026-11-04
updated: 2026-11-12
---

# ORB-007 Lint

**Milestone:** [[Orbit/Projects/P-ORB-001 Engine/Milestones/M0 Foundations|M0 Foundations]] · **Priority:** Medium · **Parent:** [[ORB-001 Foundations]]

Free prose between the header line and the first section is kept as written (F-20).

## Why
Notes drift when Obsidian or an agent writes them.

Lint finds the drift before it breaks a reader.

## Scope
- Lint.

## Notes
A fenced block is opaque (F-25): nothing inside it is a section, criterion or Log line.

```markdown
## Log
- [ ] not a criterion
- 2026-01-01: not a Log line
```

~~~text
## Acceptance criteria
- [x] not a criterion either
~~~

## Acceptance criteria
- [ ] Every LT-2 rule reports a coded problem.

## Log
- 2026-11-04: created.
