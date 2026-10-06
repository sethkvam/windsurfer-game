# 05: Make the lab's grab release match gameplay

State: open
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
- [ ] The lab and `trick_trial` show the same pose at the same point relative to touchdown, for Sail Grab, Fin Reach and Rig Transfer.
- [ ] `trick_trial` still passes for all eight tricks, and `animation_lab_test` passes.

## Comments

2026-10-05 — Decision (owner): (a). Gameplay drops the pose when the grab is released, so the release plays in the air and respects the input. Make the lab clips match.
