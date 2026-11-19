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
document_statuses:
  - Draft
  - Rejected
  - Accepted
document_final_statuses:
  - Rejected
  - Accepted
members:
  - Tyler
  - Sam
agents:
  - claude
updated: 2026-11-12T10:00:00-05:00
---

# Orbit (ORB)

Fixture team.
