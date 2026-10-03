# 24: Fix recovery into a rig-contact deadlock (A24)

Legacy ID: A24
State: open
Status: needs-triage
Category: bug
Finding: F1
Original status: Open (handling change; needs playtest evidence)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f1-multiplayer-runs-a-different-physics-model)

## What to build

After a wipeout that starts mid-tack, recovery can leave the stance in a rig-contact deadlock (rider on the wrong side of the mast, sail stuck near 0°, until reset); fix the route restart in `RiderStance`/`RigBodyContact`

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

F1 records the observed bot probe: a wipeout beginning mid-tack restarted the route at stage 1 with the rider on the wrong side of the mast. The sail stayed near 0° and the board drifted backward until reset; the shared RiderStance means players can encounter it too.

A11 → A24 was the source review's suggested priority order. A11 is not recorded as a technical blocker for this fix.

## Acceptance criteria

- [ ] Fix the route restart so a mid-tack wipeout recovers without trapping the rider and rig on opposite sides of the mast.
- [ ] Collect fresh playtest evidence for the resulting handling change.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
