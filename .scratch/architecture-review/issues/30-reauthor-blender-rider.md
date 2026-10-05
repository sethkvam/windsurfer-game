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
