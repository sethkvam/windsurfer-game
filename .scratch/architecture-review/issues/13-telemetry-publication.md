# 13: Reduce telemetry copying and publication frequency (A13)

Legacy ID: A13
State: open
Status: ready-for-agent
Category: enhancement
Finding: F4
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f4-avoidable-per-tick-work)

## What to build

Drop the second telemetry deep copy; publish HUD telemetry at 20–30 Hz

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [ ] Remove the second telemetry deep copy.
- [ ] Publish HUD telemetry at 20–30 Hz.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: done together with A14, because the HUD panels consume the telemetry snapshot.
