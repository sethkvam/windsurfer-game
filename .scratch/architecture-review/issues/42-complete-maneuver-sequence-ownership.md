# 42: Give ManeuverSequence full ownership of the change of sides

State: open
Status: needs-info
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

## Context and artifacts

[Detailed ownership and baseline notes](../review-2026-10-13.md#candidate-4--complete-change-of-sides-ownership) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#maneuver)

`RiderSim.step` derives backed/crossed/holding and calls `sequence.step`;
`RiderStance.advance` calls `sequence.command`. Both recovery paths can
interrupt. `test_wind_surfer.gd` calls private `_update_maneuver_state` and
`_update_sail_rotation`, giving a concrete place to replace private-helper
coupling with public behavior checks.

This is an ownership investigation rather than a newly reproduced handling
defect. Review owner feedback first, then pin a fresh probe baseline and keep
tick ordering explicit while moving calculations. The ADR's earlier probe
measurements remain historical evidence for that accepted decision.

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

2026-10-13 — Confirmed ADR 0001 and playtest 01 section 3 still mark owner
handling verification pending. Linked the source map and preserved report;
the prerequisite remains in place.

2026-11-23 — Triage (audit-2026-11/23): needs-info. The prerequisite still holds: playtest 01 section 3 is unanswered, so ADR 0001's handling is not yet owner-verified. Re-triage once the owner answers it in Playtest Studio.
