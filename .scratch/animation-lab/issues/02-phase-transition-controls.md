# 02: Shape animation phases and transitions

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-03
Source: [Animation Lab later recommendations](../../../docs/animation-lab-handoff.md#later-recommendations)

## What to build

Let animation authors shape entry, hold, and release explicitly, then use that control to polish common jump/landing and tack/gybe transitions.

## Context

The current editor changes pose offsets and shared response parameters. The handoff records a roughly six-tick Sail Grab entry blend and recommends evaluating per-phase weighting. Godot Curve resources are a candidate to assess against the requirement. Authoritative motion timing and trick completion remain owned by RiderSim and TrickController.

## Scope to resolve

Choose the smallest authoring representation that supports the needed phase shaping. Start with a bounded common-motion example and use its result to scope further transition work.

## Acceptance criteria

- [ ] Define the phase controls and demonstrate deliberate entry/hold/release shaping on the chosen motion.
- [ ] Preserve gameplay-owned timing, scoring, and completion rules.
- [ ] Verify the exported profile in actual normal-speed gameplay as well as the lab.
- [ ] Inspect common jump/landing and tack/gybe transitions and capture any remaining polish as bounded follow-ups before expanding signature tricks.

## Related issues

- [A25: rider limb presentation](../../architecture-review/issues/25-rider-limb-presentation.md). Coordinate shared limb-blend changes with that issue.
- [01: tack mirroring](01-trick-tack-mirroring.md), which the handoff recommends evaluating first.

## Blocked by

No hard prerequisite recorded in the source. Confirm dependencies during triage.

## Comments

2026-10-03: Captured at the owner's request. The authoring approach and implementation scope still need triage.

2026-10-05 — Triage: schedule after A25's runtime limb fixes, which change the shared limb blends. Start with Sail Grab entry/hold/release as the bounded example.
