# 07: Ease hand transfers in tacks and gybes

State: closed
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

- [x] The transfer hand's speed rises and falls instead of holding the cap, measured per tick on all four transfer clips.
- [x] Tack/gybe completion ticks in the rig replay subset stay within ±3 ticks, with no invariant errors. `rider_transfer_clearance`, `rider_stance_test` and `rig_body_contact_repro` pass.
- [x] Before/after lab renders on both directions.

## Comments

2026-10-05 — Triage: ready for an agent. Do it together with 05 and 06.

2026-10-05 — Done (agent, with [05](05-lab-grab-release-timing.md) and [06](06-jump-takeoff-landing-torso.md)); closed.

- **What changed.** A free hand used to move at a fixed 4.5 m/s (7.5 cm per
  tick). That covers a tack/gybe transfer and any reach back to the boom.
  `RiderStance._settle_free_hands` now gives it a constant-acceleration
  profile:
  - **Speeding up.** The hand starts from its actual speed last tick and
    gains 45 m/s² (about 2 cm/tick per tick).
  - **Cruising** at the old 4.5 m/s.
  - **Slowing.** It brakes at 45 m/s² onto where it will stop: the grip, or
    the point where the arm, torso or sail stops it short. That point comes
    from the same out-of-torso / out-of-sail / within-reach solve the limb
    pose already used, now shared as `_rested_hand`.
  - **The transferring hand** brakes along its remaining path to the new
    grip, not at each gate in front of the mast.

  I used no new tuning setting: the reach timing stays essentially the same.
- **Measured** (per-tick probe of the skinned hands over the lab clips, mm
  per tick):
  - Tack · port, right hand crossing. Before: 16 → 76, 75, 75, 75, 75, 75,
    50, 36, 19. After: 32, 45, 58, 70, 75, 75, 71, 53, 24, 13.
  - Its left hand onto the new grip. Before: 75 × 6 → 26. After: 75, 73,
    61, 31, 13, 7.
  - Ticks spent at the 7–7.5 cm cap, left/right hand, before → after:
    - tack port 19/17 → 17/12;
    - tack starboard 17/19 → 9/15;
    - gybe port 20/16 → 14/13;
    - gybe starboard 16/19 → 12/14.
  - The worst step is unchanged (7.5–7.7 cm).
  - The cancelled tack on port is unchanged: its peak is 2.6–3.0 cm/tick.
- **Physics and timing** (rig replay subset, sea 2, 1.6 s, no invariant
  errors):
  - Tack/gybe/reversal completion ticks are identical: 219, 219, 163, 186,
    123, and the interruption 180.
  - Minimum clearances are identical.
  - Peak limb travel per frame fell: tack port 0.145 → 0.107 m, tack
    starboard 0.145 → 0.103, gybe port 0.148 → 0.108, gybe starboard
    0.144 → 0.100, reversal 0.162 → 0.131.
- **Tests.** `rider_transfer_clearance_test`, `rig_body_contact_repro`
  (1.9 s), `rider_stance_test` (presented == headless, 209 contact-blocked
  ticks), `rider_contact_test`, `sailing_realism_test` and
  `rig_body_physics_test` pass. `trick_trial` landing/regrip ticks did not
  change from this commit alone.
- **Renders.** [Lab tack hand transfers](../../../docs/playtests/animation-lab-05-07/lab-tack-hand-transfers.jpg):
  rows are before and after for tack · port (ticks 181–189 right hand,
  211–219 left hand), then before and after for tack · starboard. Stills
  show only the spacing; the per-tick numbers above are the evidence.
- **Caveats.**
  - A hand that is cruising can still stop within one or two ticks when the
    torso moves its stopping point toward it. Example: tack port left hand
    t233–234, 64 → 30 mm.
  - The cancelled tack staged on the starboard tack had not been measured
    before. It still holds the cap for many ticks while the route reverses:
    44/40 ticks before, 20/27 after.
