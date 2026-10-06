# 05: Make the lab's grab release match gameplay

State: closed
Status: ready-for-agent
Category: bug
Created: 2026-10-05
Source: [02: phase and transition controls](02-phase-transition-controls.md), gameplay inspection

## What to fix

In gameplay a grab's pose stays on until touchdown, even after the player lets go. The Animation Lab's air clips drop it 12 ticks before touchdown. Authors therefore see and tune a mid-air release that gameplay never plays.

## Evidence

- `RiderStance._update_trick_rider_pose` falls back to the trick label when `current_grab` is empty: `"Sail Grab" in frame.current_label` keeps `pose_key = "Sail Grab"`. The label persists after the grab scores, so the pose holds until landing.
- A per-tick probe of `trick_trial` (Balanced, 2026-10-05) showed the grab released at tick 170 (port) / 484 (starboard). The stance still reported `active_pose == "Sail Grab"` until the landing tick, 173 / 488. The release curve therefore ran at touchdown, for the limbs only (see 06 for the torso).
- `catalog.gd` air clips set `current_grab` until 2.45 s and never set `current_label`. The lab pose ends at tick 147 and the board lands at tick 159.

## Decide, then make them agree

Either (a) gameplay drops the pose when the grab is released (remove the label fallback for grabs, keeping it only where it is needed), so a release plays in the air; or (b) the lab clips carry the label like gameplay, so the lab shows the pose held to touchdown. (a) changes what players see. (b) only changes the lab.

## Acceptance criteria

- [x] The owner chooses (a) or (b).
- [x] The lab and `trick_trial` show the same pose at the same point relative to touchdown, for Sail Grab, Fin Reach and Rig Transfer.
- [x] `trick_trial` still passes for all eight tricks, and `animation_lab_test` passes.

## Comments

2026-10-05 — Decision (owner): (a). Gameplay drops the pose when the grab is released, so the release plays in the air and respects the input. Make the lab clips match.

2026-10-05 — Done (agent, with [06](06-jump-takeoff-landing-torso.md) and [07](07-ease-tack-gybe-hand-transfers.md)); closed.

- **Gameplay.** `RiderStance._update_trick_rider_pose` no longer falls back
  to the trick label. A grab's pose lasts while `current_grab` is held. The
  fallback was only ever used for grabs: grind and Storm Orbit have their own
  frame flags. So `Frame.current_label` had no other reader and is removed.
- **Lab.** The grab clips (`catalog.gd`) now let go two ticks before
  touchdown (`GRAB_RELEASE_TICKS`), not twelve.
- **Measured** (per-tick probe, Balanced, the `trick_trial` staging):

  | | Port: pose ends / lands | Starboard: pose ends / lands |
  | --- | --- | --- |
  | Gameplay before | 173 / 173 (held to touchdown) | 488 / 488 |
  | Gameplay after | 172 / 173 | 486 / 488 |
  | Lab before | 147 / 159 | 147 / 159 |
  | Lab after | 157 / 159 | 157 / 159 |

  The same holds for Sail Grab, Fin Reach and Rig Transfer. Lab and
  gameplay now agree to within one tick. The staged input lets go at 0.45 m
  clearance, which on port comes one tick closer to touchdown.
- **Scoring and timing are unchanged.** On the pre-change commit and on this
  branch, all eight `trick_trial` tricks were run headless in all three
  modes on both tacks (48 cases). Take-off, grab and landing ticks, labels
  and scores are identical. Each trick passes 6/6 in about 2.1 s.
  `animation_lab_test` passes (46 replay cases, 8.8 s).
- **Renders.**
  - [Lab, Sail Grab](../../../docs/playtests/animation-lab-05-07/lab-sail-grab-takeoff-release-landing.jpg):
    rows are before and after on port, then before and after on starboard.
    Ticks 150 and 155 now still show the grab, and it releases at 157–159.
  - [Gameplay, Sail Grab, close camera](../../../docs/playtests/animation-lab-05-07/gameplay-sail-grab-close.jpg):
    rendered `trick_trial`, Balanced, both tacks, 41.8 s each run. Rows are
    before and after on port, then before and after on starboard. Columns
    are entry, hold, release, landing and sailing.
- **Caveat.** With this staged input the release plays for only one or two
  ticks before touchdown. A player who lets go earlier sees the whole
  release in the air.
