---
type: pod
id: ORB
name: Orbit
format: 2
statuses:
  - Triage
  - Backlog
  - Todo
  - In Progress
  - Blocked
  - In Review
  - Done
  - Canceled
resolves_blockers:
  - In Review
  - Done
  - Canceled
agent_forbidden_statuses:
  - Done
claim_ttl_hours: 8
labels:
  - core
  - app
  - docs
members:
  - Tyler
  - Sam
agents:
  - claude
updated: 2026-11-12T10:00:00-05:00
---

# Orbit (ORB)

Fixture team.
