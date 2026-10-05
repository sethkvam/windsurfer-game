# 11: Synchronize multiplayer weather and simulation time (A11)

Legacy ID: A11
State: open
Status: ready-for-agent
Category: bug
Finding: F1
Original status: Open (after A10)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f1-multiplayer-runs-a-different-physics-model)

## What to build

Sync weather snapshot + simulation clock; drop the multiplayer flat-water lock

## Blocked by

- [A10: Run shared rider physics on the host](10-host-rider-physics.md) — closed at migration.

## Context

The F1 resolution records shared host-side rider physics as complete under A10. Wind clocks and multiplayer flat water remain the known gap addressed here.

## Acceptance criteria

- [ ] Synchronize the weather snapshot and simulation clock between the host and clients.
- [ ] Remove the multiplayer flat-water lock.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: multiplayer needs the same weather and sea as solo play, and Big Wave Sets online depend on it. Scheduled in the first build wave.
