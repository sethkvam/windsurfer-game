# 02: Seat a human who joins a Warboard room

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`ModeAuthority._seat_waiting_human` swaps the Storm bot for a waiting human, but it only runs on a repeat `join-mode warboard`, which only the host's own hello sends. A client who joins mid-room gets `not-a-player` on every move.

## Acceptance criteria

- [ ] A test joins a second human to a running Warboard room and that human holds the Storm seat; it failed before the fix.
- [ ] A third human who joins finds no free seat and the match is unchanged.
- [ ] `validate.sh` passes.

## Comments
