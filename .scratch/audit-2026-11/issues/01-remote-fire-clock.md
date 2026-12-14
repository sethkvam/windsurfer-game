# 01: Let remote riders fire whatever their process uptime

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The host rejects a fire command as `stale-clock` when the client's `client_time_ms` is more than 30 s from the host's room clock. The client stamps its own `Time.get_ticks_msec()` (`network/local_input_source.gd`), an unrelated clock, so a client whose game started more than 30 s apart from the host's can never fire, and a solo room paused for 30 s in total disables the player's own weapon. The client chooses the value, so the window protects nothing.

## Acceptance criteria

- [x] A test fires from a client whose clock is far from the host's and the shot is accepted; it failed before the fix.
- [x] `CombatAuthority` no longer compares `client_time_ms` with the room clock; the field stays in the wire format.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Removed the `stale-clock` comparison and `MAX_CLIENT_CLOCK_SKEW_MS` from `CombatAuthority._validate_fire`. `client_time_ms` is still required and checked non-negative by the contract and the fire shape check, so the wire format is unchanged. `combat_authority_test` now fires with `client_time_ms = 9_000_000` against a room clock of 1000 ms and expects the shot. Before the fix it failed with `{ "code": "stale-clock", ... }`; after it, `combat_authority_test` and `native_game_server_test` pass.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
