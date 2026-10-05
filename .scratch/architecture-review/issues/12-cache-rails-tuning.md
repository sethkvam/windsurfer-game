# 12: Cache grind rails and sailing tuning (A12)

Legacy ID: A12
State: open
Status: ready-for-agent
Category: enhancement
Finding: F4
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f4-avoidable-per-tick-work)

## What to build

Cache the grind-rail list; cache sailing tuning until settings change

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [ ] Cache the grind-rail list.
- [ ] Cache sailing tuning until settings change.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: small and self-contained; bundled with A27's measurement so the effect is measured.
