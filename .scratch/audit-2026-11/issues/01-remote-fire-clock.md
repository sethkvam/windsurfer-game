# 01: Let remote riders fire whatever their process uptime

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The host rejects a fire command as `stale-clock` when the client's `client_time_ms` is more than 30 s from the host's room clock. The client stamps its own `Time.get_ticks_msec()` (`network/local_input_source.gd`), an unrelated clock, so a client whose game started more than 30 s apart from the host's can never fire, and a solo room paused for 30 s in total disables the player's own weapon. The client chooses the value, so the window protects nothing.

## Acceptance criteria

- [ ] A test fires from a client whose clock is far from the host's and the shot is accepted; it failed before the fix.
- [ ] `CombatAuthority` no longer compares `client_time_ms` with the room clock; the field stays in the wire format.
- [ ] `validate.sh` passes.

## Comments
