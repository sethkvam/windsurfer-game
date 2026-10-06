# 06: Keep the torso continuous through jump take-off and landing

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-05
Source: [02: phase and transition controls](02-phase-transition-controls.md), jump/landing inspection

## What to build

The torso jumps at touchdown, and leaves the sailing hang abruptly at take-off. Make both continuous. Authored entry/release curves (02) can then shape them.

## Evidence (2026-10-05)

- **Landing pop.** `RiderSim` calls `stance.clear_trick_pose(false)` on landing. That sets `rider = RIDER_BASE` in one tick, and the sailing pose then eases from there. In `trick_trial` (Balanced) the torso was holding the Sail Grab lean at touchdown: x −0.044 m, roll −4.3° on port; x +0.068 m, roll +6.3° on starboard. The landing tick read exactly 0 / 0°, and the next tick read −0.031 m / −3.2°. The torso snaps to centre and straight back. The presentation shows `stance.rider` directly, so this pop is visible. A grab release cannot smooth it, because the stance ignores release curves at landing. Only the limbs follow them.
- **Take-off.** The Airborne pose targets the centred, upright rest torso. At take-off the rider leaves the sailing hang (x 0.36 m, roll 11.5°) and reaches the centre in about 12 ticks at 5 cm and 3.3° per tick. The legs stay straight in the air; there is no tuck. Lab sheet: [jump, tack and gybe](../../../docs/playtests/animation-lab-02/jump-tack-gybe-transitions.jpg), top row.
- A pose curve can already shape Airborne's entry (take-off), since Airborne is a tuning pose. Landing needs the code change above.

## Scope

1. On landing, keep the in-flight torso and let the sailing stance ease from it. Optionally apply the leaving pose's release curve to the torso, as the stance already does for mid-air switches. This touches shared physics: keep `rider_stance_test` (presented == headless), the rig replay and all `trick_trial` tricks green.
2. Then author Airborne entry/release in the lab, and optionally a small leg tuck through `pose_offsets`, and compare in gameplay.

## Acceptance criteria

- [ ] No single-tick torso jump larger than the normal per-tick motion (5 cm, 3.5°) at touchdown, on both tacks, in `trick_trial` for every trick.
- [ ] Scoring, landing labels and regrip timing are unchanged in `trick_trial`.
- [ ] Before/after lab and gameplay renders of jump and Sail Grab.

## Comments

2026-10-05 — Triage: ready for an agent. Do it together with 05 and 07, since all three change how poses blend into and out of tricks and manoeuvres.
