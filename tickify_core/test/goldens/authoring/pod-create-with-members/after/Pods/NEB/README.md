---
type: pod
id: NEB
name: Nebula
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
project_statuses:
  - Backlog
  - Scoping
  - In Progress
  - Completed
  - Live
  - Canceled
project_labels: []
document_statuses:
  - Draft
  - Rejected
  - Approved
document_final_statuses:
  - Rejected
  - Approved
members:
  - Sam
  - Tyler
agents:
  - claude
updated: 2026-11-12T10:00:00-05:00
---

# Nebula (NEB)

What this pod owns, and how it works.
