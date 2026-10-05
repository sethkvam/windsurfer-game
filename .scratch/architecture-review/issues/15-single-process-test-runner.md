# 15: Run the test suite in one Godot process (A15)

Legacy ID: A15
State: open
Status: ready-for-agent
Category: enhancement
Finding: F5
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f5-test-and-tooling-gaps)

## What to build

Single-process test runner with a shared base test class

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [ ] Run the test suite in one Godot process with a shared base test class.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: the suite is 63 scripts plus a replay, each a separate Godot launch. A single runner speeds every later change in the backlog.
