# 47: Send the host's weather only when it changes

State: closed
Category: enhancement
Created: 2026-10-15
Source: [A11](11-multiplayer-weather-clock.md) caveat on snapshot size

## Problem and intended behavior

Since A11 every 20 Hz snapshot carries the host's whole `world`
(`WindField.host_state()`): clock, weather, wind transition, sea and shifts.
Measured in the main scene, that is 1,356 bytes per snapshot, about 27 KB/s per
client, though only the clock changes on most ticks. The host's weather
director publishes a new forecast about four times a second.

Send the clock in every snapshot and the rest only when it changes. Snapshots
are `unreliable_ordered`, so a lost one must not leave a client on stale
weather for long, and a rider who joins needs the whole world at once.

## Acceptance criteria

- [x] Between changes a snapshot's `world` carries only the host's clock, which
      a following client slews to as before.
- [x] A change, a keyframe at least every second, and the broadcast after a
      rider joins carry the whole world.
- [x] A client that has never had a whole world ignores a clock-only one.
- [x] The protocol version records the change.
- [x] Measure the bytes sent per client before and after.

## Comments

2026-10-15 — Filed and implemented (Claude) at the owner's request.

`NativeGameServer._world_state` compares `host_state()` without its clock to
the world last sent whole. It sends `{"time": …}` when nothing else changed
and the keyframe (`NetworkContract.WORLD_KEYFRAME_MS`, 1000 ms) is not due.
`join_peer` clears the record after building its own reply, so the next
broadcast is whole for the new rider. `WindField.apply_host_state` follows a
clock-only world through the same slew as before, and only once
`follows_host` is set. `NetworkGameplayBridge` updates the weather
presentation only from whole worlds. `PROTOCOL_VERSION` is 12.

Measured with a probe hosting from the main scene in Freeride for 60 s at
20 Hz (Godot 4.7.2): 225 of 1,200 snapshots carried the whole world. World
bytes per snapshot fell from 1,356 to a mean of 280, so 27.1 KB/s to
5.6 KB/s per client. A clock-only world is 32 bytes.

Verification: `native_game_server_test` now checks that an unchanged world
sends only its clock, a client keeps the host's wind across it, a fresh client
ignores it, and keyframes, weather changes and joins send the whole world.
`wind_shift_test`, `wave_runtime_test` and `network_contract_test` pass.
Live two-machine play is still covered by
[playtest 02 §5](../../playtests/issues/02-big-wave-sets-session.md).
