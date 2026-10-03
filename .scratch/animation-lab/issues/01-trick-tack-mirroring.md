# 01: Mirror trick poses by tack

State: open
Status: needs-triage
Category: bug
Created: 2026-10-03
Source: [Animation Lab remaining gaps](../../../docs/animation-lab-handoff.md#remaining-gaps)

## What to build

Make trick poses respond to the rider's tack so leaning and reaching remain appropriate relative to the sail on port and starboard.

## Context

The handoff records trick poses authored in rider space without accounting for stance side. The adopted Sail Grab leans into the rig on port and away from the sail on starboard. Mirroring affects every trick and belongs in the shared rider stance model so displayed and headless riders retain the same physical state.

## Acceptance criteria

- [ ] Define how trick rotations, limb roles, and hand/foot targets map between port and starboard.
- [ ] Verify entry, hold, release, landing, and return to sailing with both-tack gameplay renders.
- [ ] Inspect the other tricks affected by shared mirroring and retain consistent contact/support behavior between displayed and headless riders.

## Related issues

- [A25: rider limb presentation](../../architecture-review/issues/25-rider-limb-presentation.md) covers related limb and trick-pose corrections.

## Blocked by

No hard prerequisite recorded in the source. The handoff recommends this first.

## Comments

2026-10-03: Captured from the handoff at the owner's request. Implementation and animation-quality approval remain pending.
