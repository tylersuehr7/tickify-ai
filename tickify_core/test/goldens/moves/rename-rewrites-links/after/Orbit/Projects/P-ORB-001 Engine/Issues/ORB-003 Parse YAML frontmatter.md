---
id: ORB-003
title: "Parse YAML frontmatter"
type: issue
status: In Review
milestone: M0
priority: 3
labels:
  - core
blocked_by:
  - "[[ORB-002 Repo skeleton]]"
parent: "[[ORB-001 Foundations]]"
waiting_on: []
tdp_ids: []
estimate:
created: 2026-11-03
updated: 2026-11-12
---

# ORB-003 Parse YAML frontmatter

**Milestone:** [[Orbit/Projects/P-ORB-001 Engine/Milestones/M0 Foundations|M0 Foundations]] · **Priority:** Medium · **Parent:** [[ORB-001 Foundations]]

## Why
Parse frontmatter is needed.

## Scope
- Parse frontmatter.

## Acceptance criteria
- [x] Scalars and block lists parse.
  Continuation: flow lists too (F-14), on an indented line (F-23).
- [x] Dates parse as dates.

## Log
- 2026-11-03: created.
- 2026-11-05 (agent, session orb-m0-2): both criteria green; In Review.
