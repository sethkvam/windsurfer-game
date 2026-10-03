# 01: Mirror trick poses by tack

State: open
Status: ready-for-human
Category: bug
Created: 2026-10-03
Source: [Animation Lab remaining gaps](../../../docs/animation-lab-handoff.md#remaining-gaps)

## What to build

Make trick poses respond to the rider's tack so leaning and reaching remain appropriate relative to the sail on port and starboard.

## Context

The handoff records trick poses authored in rider space without accounting for stance side. The adopted Sail Grab leans into the rig on port and away from the sail on starboard. Mirroring affects every trick and belongs in the shared rider stance model so displayed and headless riders retain the same physical state.

## Acceptance criteria

- [x] Define how trick rotations, limb roles, and hand/foot targets map between port and starboard.
- [x] Verify entry, hold, release, landing, and return to sailing with both-tack gameplay renders.
- [x] Inspect the other tricks affected by shared mirroring and retain consistent contact/support behavior between displayed and headless riders.

## Related issues

- [A25: rider limb presentation](../../architecture-review/issues/25-rider-limb-presentation.md) covers related limb and trick-pose corrections.

## Blocked by

No hard prerequisite recorded in the source. The handoff recommends this first.

## Comments

2026-10-03: Captured from the handoff at the owner's request. Implementation and animation-quality approval remain pending.

2026-10-03: Implemented in `RiderStance._update_trick_rider_pose`.

- **Mapping.** Trick poses and their tuning (pose offsets, hand/foot targets)
  stay authored on port tack, with the sail to +X (`stance_side` +1). On
  starboard the finished pose reflects across the board's centreline. The
  body's sideways offset changes sign. Body and limb Euler angles keep X and
  flip Y and Z. The left and right arms swap, and so do the legs. A target
  authored for `left_hand` drives the right hand at the mirrored point. A
  grind's balance stays on its physical side: it is converted into authored
  space before the mirror. `stance_side` is frozen in the air, so the mirror
  can't flip mid-trick.
- **Lab.** Pin, drag and handle placement convert between the shown limb and
  the stored port-tack target (`trick_end_joint`, `mirror_trick_point`).
  The X/Y/Z fields show the port value. Trails stay on the physical hands and
  feet. Both are documented in `docs/animation-lab.md`.
- **Known limit.** The rest skeleton is asymmetric: the left foot sits forward
  of the right one. So a mirrored leg rotation lands near the exact mirror,
  not on it. Arms, body and targets mirror exactly.
- **Regressions.** `rider_stance_test._test_trick_poses_mirror_by_tack` holds
  Sail Grab and Fin Reach on each tack, using a profile that adds an offset and
  a target. It checks the body position, lean, both hands and the swapped leg
  against the exact mirror, and checks that a grind balance leans the same way
  on both tacks. `animation_lab_test` now pins a target on starboard. It checks that the
  stored value is the port position and that the handle sits on the mirrored
  hand.
- **Gameplay.** Agent-run, Godot 4.7.2, Apple M3 Pro. `trick_trial` passes
  6/6 (3 realism modes × both tacks) for Sail Grab, Fin Reach, Rig Transfer,
  360 spin and back loop, about 2.1 s each. Rendered Balanced-mode close views
  of Sail Grab and Fin Reach pass 2/2, about 22.4 s each. On starboard the
  Sail Grab now reaches the mast with the right hand and leans into the rig.
  Before, it leaned away from the sail. Release, landing and the return to
  sailing look normal on both tacks. The trial's Fin Reach camera looks
  through the sail on port. That comes from the existing camera rule (Fin
  Reach has no sideways body offset to choose a side by) and is unrelated to
  this change.
- **Still green.** `rider_stance`, `animation_lab` and the CI rig input replay
  (no invariant errors). Full validation: the other 58 `validate.sh` scripts,
  the rig input replay and the main-scene smoke passed in 86 s. They ran
  through a copy of the script without `animation_lab_test`, which can't
  write the macOS temp directory inside the agent sandbox. That test passed
  separately as a bare command in 11.4 s.

`ready-for-human`: an animation-quality look at tricks on both tacks is added
to [playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
