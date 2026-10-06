# 07: Ease hand transfers in tacks and gybes

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-05
Source: [02: phase and transition controls](02-phase-transition-controls.md), tack/gybe inspection

## What to build

Hands crossing the mast in tacks and gybes move at a constant capped speed. They start and stop abruptly, which reads as mechanical. Give the transfer an eased speed profile: accelerate off the boom, slow onto the mast or new grip.

## Evidence (2026-10-05)

- `RiderStance` moves a transferring hand with `move_toward(..., 4.5 * _pose_delta)`, a fixed 7.5 cm per tick. A per-tick probe over the lab clips found the worst skinned-hand step pinned at 0.075–0.077 m in all four transfer clips (tack and gybe, both directions). The hands run at the cap for most of the reach.
- Torso and feet are smooth: the worst torso step is the same 5 cm take-off/settle step as sailing, and the knees peak at 4 cm. Lab sheet: [jump, tack and gybe](../../../docs/playtests/animation-lab-02/jump-tack-gybe-transitions.jpg), middle and bottom rows.
- The cancelled tack (`reversal`) is already smooth (hand peak 2.6 cm per tick).

## Scope

Shape the hand path speed with an ease (for example smoothstep over the reach distance, or one more `pose_phases`-style setting under a "Transfer" entry). Keep the reach timing that `rig_body_contact` and the route stages depend on. This is shared physics: hands decide grips and contact.

## Acceptance criteria

- [ ] The transfer hand's speed rises and falls instead of holding the cap, measured per tick on all four transfer clips.
- [ ] Tack/gybe completion ticks in the rig replay subset stay within ±3 ticks, with no invariant errors. `rider_transfer_clearance`, `rider_stance_test` and `rig_body_contact_repro` pass.
- [ ] Before/after lab renders on both directions.

## Comments

2026-10-05 — Triage: ready for an agent. Do it together with 05 and 06.
