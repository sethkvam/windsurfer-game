# 30: Decide whether to re-author the Blender rider (A30)

State: open
Status: needs-info
Category: enhancement
Created: 2026-10-05
Source: owner decision on [A25](25-rider-limb-presentation.md)
Blocked by: 25

## What to build

Re-author the rider in Blender (proportions, shorts, skinned mesh) if the
runtime limb fixes from A25 still leave the rider looking unnatural.

## Context

On 2026-10-05 the owner chose to do A25's runtime fixes first and keep the
re-authoring as a follow-up. A25's renders on both tacks are the input to this
decision. The bow-legged authored skeleton (knees wider than hips and feet) is
the part runtime fixes can only hide, not correct.

## Acceptance criteria

- [ ] Compare A25's before/after renders and decide with the owner whether the
      remaining artefacts justify re-authoring.
- [ ] If yes, scope the Blender changes (skeleton proportions, shorts, skinning)
      and the asset-import and rider-customization tests they touch.

## Comments

2026-10-05: A25's runtime fixes and before/after renders are in. Its comment
lists what the runtime can't fix. Two points matter most here:

- **Hip skin.** The legs are turned in about 90° from the turned-out rest pose,
  which bulges the hip and shorts skin.
- **Arm length.** The skinned arms are about 0.15 m shorter than the
  stance's joint table, so a gripping palm can sit 5–13 cm off the boom while
  planing or tacking. A re-author would also need the `Pose*` anchors and
  `RiderStance.JOINTS` to match the bones.

2026-10-13: Harness lines
([gear-and-tactics 04](../../gear-and-tactics/issues/04-harness-lines.md))
narrow the arm-length point. A planing rider is now hooked in, and hooked in
the stance bends the arms to about the skinned arm's reach. At 16 m/s the mean
palm gap falls from 8.0 cm (max 11.4) to 1.1 cm (max 2.2). What remains for
this decision: the unhooked mid-tack/gybe gap (up to 13 cm), the hip skin and
the rigid wrists.

2026-10-13: [Visuals 05](../../visuals/issues/05-rider-secondary-motion.md)
adds springs (carve lean, landing dip, torso lag, breathing, free-hand
follow-through) as the owner asked to try before deciding this. Two findings
bear on the decision:

- **No cloth bones.** `RiderBody` is a single skinned mesh; the shorts and
  harness have no bones of their own, so they cannot spring independently. A
  re-author that wants them to move would add hem and harness-hook bones.
- **Arm reach limits the lean.** The body leans only as far as gripping hands
  can still reach the boom, so the short skinned arms (above) also cap how
  far the body can sway.

[Playtest 03 §5](../../playtests/issues/03-visuals-session.md) asks the owner
whether the rider still needs re-authoring with the springs in.
