# 25: Improve unnatural rider limbs and trick transitions (A25)

Legacy ID: A25
State: open
Status: ready-for-agent
Category: bug
Finding: Playtest
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#action-list)

## What to build

Rider arms/legs look unnatural (owner screenshot 2026-10-02): wishbone/upside-down-U legs from a bow-legged authored skeleton (knees wider than hips and feet) and knee IK; shorts read narrow-at-hip/wide-at-knee because rigid segments are posed and stretched by `RiderPresentation._pose_segment`; arms slightly uncanny (rigid segments, elbow pole). Tricks rotate whole limbs rigidly and pop back to IK. Decide between re-authoring the Blender rider (proportions, shorts, skinned mesh) and runtime fixes (pole vectors, no segment stretch, IK trick limbs with blends); verify with Animation Lab and gameplay renders on both tacks

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

The source records an owner screenshot dated 2026-10-02 and a pending choice between authored-rider changes and runtime fixes. Its full symptom and option list is preserved above. Reassess the current Animation Lab and gameplay behavior before choosing the implementation.

## Acceptance criteria

- [ ] Decide between re-authoring the Blender rider and runtime limb-presentation fixes.
- [ ] Verify rider limbs and trick transitions with Animation Lab and gameplay renders on both tacks.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-03: Related Animation Lab follow-ups now track [tack mirroring](../../animation-lab/issues/01-trick-tack-mirroring.md) and [phase/transition controls](../../animation-lab/issues/02-phase-transition-controls.md). Coordinate shared limb-blend work with those issues.

2026-10-05 — Decision (owner): runtime fixes first (pole vectors, no segment stretch, IK-driven limbs during tricks with blends), verified in the Animation Lab and gameplay renders on both tacks. Re-authoring the Blender rider gets its own follow-up, decided once the runtime result has been rendered.
