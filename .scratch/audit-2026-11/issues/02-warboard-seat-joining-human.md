# 02: Seat a human who joins a Warboard room

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`ModeAuthority._seat_waiting_human` swaps the Storm bot for a waiting human, but it only runs on a repeat `join-mode warboard`, which only the host's own hello sends. A client who joins mid-room gets `not-a-player` on every move.

## Acceptance criteria

- [x] A test joins a second human to a running Warboard room and that human holds the Storm seat; it failed before the fix.
- [x] A third human who joins finds no free seat and the match is unchanged.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `NativeGameServer.join_peer` now calls a new `ModeAuthority.add_player(players, now_ms)`. While the Warboard runs, that seats the joining human through the existing `_seat_waiting_human` (Storm seat only, only while a bot holds it, mid-match included) and re-syncs the match, so the new player's id is in `match.scores` in the join snapshot. `native_game_server_test` `_test_warboard_seats_a_joining_human` covers it: the host starts a Warboard alone with the Squall bot, peer 2 joins after the countdown and moves `storm-reef` on Storm's turn, and peer 3 joins and gets `not-a-player` with `match` and `warboard` unchanged. Before the fix peer 2's move failed with `{ "code": "not-a-player", ... }`; now `native_game_server_test`, `mode_authority_test`, `warboard_authority_test` and `match_phase_test` pass. The host's repeat `join-mode warboard` still seats a waiting human. That still matters in one case: a seated Storm human leaves (a bot takes the seat) while a third human waits.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
