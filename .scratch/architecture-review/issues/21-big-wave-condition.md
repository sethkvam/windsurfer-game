# 21: Prototype massive physically rideable waves (A21)

Legacy ID: A21
State: open
Status: needs-triage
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
- [ ] Players can climb, descend, and sail across steep wave faces.
- [ ] Wave motion affects board movement, rider balance, and wipeouts.
- [ ] Visual cues clearly communicate the crest and direction of travel.
- [ ] Riding and recovery remain usable in the new condition.

## Next step

Define a bounded wave preset and prototype it in a native sailing session.
Evaluate readability, rideability, and recovery before deciding whether curling
crests and whitewater justify the additional breaking-wave simulation work.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
