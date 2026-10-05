# 21: Prototype massive physically rideable waves (A21)

Legacy ID: A21
State: open
Status: ready-for-human
Category: enhancement
Finding: Ideas
Original status: Backlog (milestone prerequisite complete)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Prototype one selectable big-wave condition inspired by Interstellar's scale and Jaws/Peʻahi surfing, with physically rideable swells; scope in `todo-interstellar-like-jaws-waves.txt`

## Blocked by

- [A1: Run uncoached first-session playtests](01-first-session-playtests.md) — closed at migration.

## Context

The owner confirmed the first-session milestone prerequisite complete on 2026-10-01. The detailed scope below was agreed with the owner on that date and migrated from `todo-interstellar-like-jaws-waves.txt`.

## Goal

Combine Interstellar's scale and sense of awe with Jaws/Peʻahi-style big-wave
surfing: approaching wave sets, steep faces, and meaningful sailing decisions.

## First scope

Add one selectable big-wave condition using the existing wave and board-contact
systems. Start with dramatic open-ocean swells. Assess breaking surf after the
initial condition is readable and rideable.

## Acceptance criteria

- [ ] Approaching wave sets and crests give players time to choose a line.
- [x] Players can climb, descend, and sail across steep wave faces.
- [x] Wave motion affects board movement, rider balance, and wipeouts.
- [ ] Visual cues clearly communicate the crest and direction of travel.
- [x] Riding and recovery remain usable in the new condition.

## Next step

Owner playtest the open-ocean prototype in
[playtest 02](../../playtests/issues/02-big-wave-sets-session.md). Use that
feedback before deciding whether curling crests and whitewater justify
breaking-wave simulation work.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-04: Built the bounded prototype on `t3code/build-big-wave-story`.
Settings → Sea condition → **Big Wave Sets** selects and persists three long
swells on top of Rolling Swell, forming approximately 74-second sets with
3.2–11.9 m measured relief. Physical contact, orbiting water, downhill force,
board attitude, existing balance/wipeout behavior, and recovery consume the
shared wave sampler. Crest caps and darker leading faces follow the physical
ridge. Long swells fade continuously over 12 seconds; chase-camera clearance
and ocean culling bounds cover the larger displacement.

Validation: 63 regression scripts plus six rig-input replay cases and main-scene
smoke passed in 115.01 s. Focused native riding/recovery replay passed in 23.24 s;
GPU readback across all four sea states passed (big-wave maximum error 0.0558 m,
including quantization/interpolation). All three art styles were inspected.
The checklist above records implementation and agent verification; owner
assessment of readability, challenge and feel is still pending. The prototype
retains the existing offline sea boundary and defers breaking surf. Reef-shelf
pinning discovered in a separate obstacle-contact replay is tracked as
[A29](29-big-wave-reef-contact.md). Controls, reproducible commands and numeric
receipts are in [the feature notes](../../../docs/big-wave-sets.md).

2026-10-04 (review): Reopened as `ready-for-human`. Like A17 and A24, the code
and replays are done but crest readability and warning time need an owner
playtest, so those two criteria stay unchecked until
[playtest 02](../../playtests/issues/02-big-wave-sets-session.md). The reef
pinning in A29 also applied to islands; both are fixed by shoaling the long
swells near fixed obstacles (see A29).
