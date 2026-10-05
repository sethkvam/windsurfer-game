# 18: Improve real-physics bots (A18)

Legacy ID: A18
State: open
Status: ready-for-agent
Category: enhancement
Finding: Ideas
Original status: Open (after A10)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Real-physics bots

## Blocked by

- [A10: Run shared rider physics on the host](10-host-rider-physics.md) — closed at migration.

## Context

The F1 resolution for A10 already records bots using the shared rider physics, an upwind tack strategy, and a no-headway restart. It explicitly leaves better bots to A18. Confirm the remaining improvement scope during triage.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: scope is (1) bots that round course marks and gybe downwind instead of only tacking upwind, (2) bots that steer around islands and the reef, and (3) a way out of irons. Each is checked with a headless bot probe on `NativeGameServer`.
