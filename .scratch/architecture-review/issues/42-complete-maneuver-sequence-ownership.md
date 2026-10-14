# 42: Give ManeuverSequence full ownership of the change of sides

State: open
Status: needs-triage
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 4 (Worth exploring)
Prerequisite: ADR 0001 owner playtest and review of its findings

## Problem and proposal

The change-of-sides decision still spans `godot/player/rider_sim.gd` and
`godot/physics/rider_stance.gd`: inputs are derived in the sim and sequence entry
points are called from different modules. Let `maneuver_sequence.gd` accept the
raw decision inputs once per tick and own the side and phase; the stance poses
the result and `rig_body_contact.gd` advances the route.

This extends [ADR 0001](../../../docs/adr/0001-maneuver-phases.md). Preserve
its wind-target decision and declared force schedules. First review the pending
[owner playtest, section 3](../../playtests/issues/01-game-feel-and-recovery-session.md).

## Acceptance criteria

- [ ] One sequence update owns side/phase decisions for tacks, gybes and walks
      round the mast, including cancellation and reversal.
- [ ] Stance and simulation consume the same decision without re-deriving it.
- [ ] Focused tests use the public sequence contract; replace relevant tests of
      private RiderSim decision helpers.
- [ ] Compare `godot/tools/maneuver_probe.gd` against a recorded baseline on the
      same cases and document any change in stalls, catapults and bot progress.
- [ ] Update ADR 0001 with the resulting ownership and evidence, keeping owner
      handling feedback distinct from probe results.

## Comments

2026-10-13 — Investigation candidate. Wait for the prerequisite playtest before
committing to this further refactor of the newly changed maneuver behavior.
