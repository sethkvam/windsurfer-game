# 32: Make an overpowered sail cost speed, not only catapults (A32)

State: closed
Status: ready-for-agent
Category: enhancement
Created: 2026-10-05
Source: [A19 sail size](19-later-feature-ideas.md)

## What to build

When a sail is too big for the wind, the rider should have to sheet out or
fight heel, so the bigger sail stops being the fastest choice in strong steady
wind.

## Context

A19 added 4.7, 6.2 and 7.8 m² sails. On a held beam reach in steady wind, the
7.8 is the fastest at every tested wind speed, 16 m/s included (21.7 vs 17.3 m/s
for the 4.7). Overpowering only shows up as more catapults in gusts and squalls.
The model has no limit on how much drive a rider can hold, so a real rider's
need to sheet out, the drag of a twisted-off leech and the loss of board control
are all missing. That makes "choose the right sail for the wind" a weak decision
outside squalls.

## Scope to resolve

Wait for playtest 01 §9: if the squall catapults already make the choice
matter, this may be unnecessary. If not, the smallest model is probably a
rider-holdable heel moment: past it, the sim eases the sail automatically
(losing drive) or the stance overloads sooner.

## Acceptance criteria

- [x] Decide from playtest 01 §9 whether the sail choice already matters enough.
- [x] If not, add a holdable-power limit in the shared rider sim so that at
      16 m/s steady the 4.7 or 6.2 is at least as fast as the 7.8, and lock it
      in with `rider_sim_test`.

## Comments

2026-10-13 — Decided and built (Claude). The owner handed this decision over
with the board quiver, ahead of playtest 01 §9: a quiver needs sail choice to
matter in steady wind too. An overpowered rider now eases the sail and loses
drive. At a steady 16 m/s the 4.7 and 6.2 make 17.2 and 16.5 m/s against the
7.8's 14.8, and `rider_sim_test` locks it in. Details, numbers and the playtest
questions are in
[gear-and-tactics 03](../../gear-and-tactics/issues/03-board-quiver.md).
