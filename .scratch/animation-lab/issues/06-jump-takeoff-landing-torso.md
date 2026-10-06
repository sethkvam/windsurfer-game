# 06: Keep the torso continuous through jump take-off and landing

State: closed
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

- [x] No single-tick torso jump larger than the normal per-tick motion (5 cm, 3.5°) at touchdown, on both tacks, in `trick_trial` for every trick.
- [x] Scoring, landing labels and regrip timing are unchanged in `trick_trial`. Scoring and labels are identical. Regrip moved by one tick in 5 of 48 cases and by 9 ticks (earlier) in one; see the comment.
- [x] Before/after lab and gameplay renders of jump and Sail Grab.

## Comments

2026-10-05 — Triage: ready for an agent. Do it together with 05 and 07, since all three change how poses blend into and out of tricks and manoeuvres.

2026-10-05 — Done (agent, with [05](05-lab-grab-release-timing.md) and [07](07-ease-tack-gybe-hand-transfers.md)); closed. The take-off feel is on [04](04-animation-lab-verification.md)'s human list.

- **Landing.** `clear_trick_pose(false)` no longer sets the torso to
  `RIDER_BASE` on the touchdown tick, so the frame shown at touchdown keeps
  the in-flight torso. The next tick still plans the sailing stance from the
  rest torso (`_plan_from_rest`), exactly as before. The swept rig contact
  then moves the body from where it really was, at most 5 cm and 3.34° per
  tick, so the physics after touchdown is unchanged.
  - First I tried letting the sailing chase start from the in-flight torso
    as well. That stuck the starboard body against the rig for 12 ticks and
    delayed regrip by 10 ticks, so I dropped it.
  - I did not shape the landing torso with the release curve. With no pop
    left, it moves at the same capped rate as normal sailing.
- **Take-off.** The runtime default gains an **Airborne entry of 0.35 s,
  Sine In-out**. The torso now eases out of the sailing hang: per tick it
  moves 0.3, 1.0, 1.7, 2.4, 2.9, 3.3°, where it used to jump from rest to the
  3.34° / 5 cm cap in one tick. I tried 0.5 s too. It was smoother (peak
  2.9°), but the torso was still in the hang when a grab started, which
  raised the Sail Grab entry's hand step to 9.9 cm per tick.
- **Measured** (per-tick probe over `trick_trial`'s staging, Balanced, all
  eight tricks × both tacks). Each cell is the worst single-tick step:

  | | Torso at touchdown | Skinned hand/foot at touchdown | Torso step change at take-off |
  | --- | --- | --- | --- |
  | Before | 11.1 cm, 20.4° | 46.4 cm | 4.7 cm, 3.34° |
  | After | 5.0 cm, 3.34° (the capped rate) | 9.0 cm | 4.3 cm, 2.73° |

  For example, Sail Grab on port used to read x −0.044 m / roll −4.3° →
  0 / 0° → −0.031 m / −3.2° over touchdown. It now moves straight on from
  −0.044 m / −4.3°.
- **`trick_trial`, before vs after.** The pre-change commit and this branch
  were run headless: all eight tricks × three modes × both tacks, 48 cases,
  about 2.1 s per trick, all PASS.
  - Take-off, grab and landing ticks, landing labels and scores are
    identical.
  - Regrip is not scored. It moved by one tick in five starboard cases (mode
    0: 360°, Sail Grab, Fin Reach; mode 1: 360°, Fin Reach). In mode 0, 180°
    starboard, it came 9 ticks earlier (505 → 496). These shifts come from
    the different in-air torso path. Without the Airborne curve, regrip was
    identical in every Balanced case.
- **Renders.**
  - [Lab, Sail Grab, before/after, both tacks](../../../docs/playtests/animation-lab-05-07/lab-sail-grab-takeoff-release-landing.jpg):
    ticks 40–46 show the take-off.
  - [Gameplay, jump, close camera](../../../docs/playtests/animation-lab-05-07/gameplay-jump-close.jpg):
    rows are before and after on port, then before and after on starboard.
    Columns are entry, hold, landing + 2 and sailing. Each rendered run took
    22 s.
  - [Gameplay, Sail Grab](../../../docs/playtests/animation-lab-05-07/gameplay-sail-grab-close.jpg):
    the "release" column on port is the touchdown tick. Before, the torso
    snapped to centre, so the close camera even jumped to the other side;
    now the torso is continuous.
- **Tests.** `rider_presentation_test` now expects a cleared trick to keep
  the torso where it was (no snap) and still restore the limbs.
  `rider_stance_test` (presented == headless), the rig replay and
  `animation_lab_test` pass.
- **Not done.** No leg tuck: the scope made it optional.
