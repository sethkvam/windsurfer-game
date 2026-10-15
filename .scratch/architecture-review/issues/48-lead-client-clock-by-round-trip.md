# 48: Run a client's world clock a round trip ahead of the host's snapshots

State: open
Status: ready-for-human
Category: bug
Created: 2026-10-15
Source: [A11](11-multiplayer-weather-clock.md) caveat on client clock lag

## What happened

A client adopts the clock in each host snapshot as it arrives, so its wind and
sea run half a round trip behind the host. Its own input then reaches the host
half a round trip after the client sailed it, so the host simulates that input
on water a whole round trip later than the client predicted it on. The
client's 18 % position correction has to absorb the difference.

Measured with a probe sampling one `WindField` against itself a round trip
apart (120 s, 10 points, 14 m/s gusty wind):

| Round trip | Wind | Gentle Chop height | Rolling Swell height | Big Wave Sets height |
| --- | --- | --- | --- | --- |
| 50 ms | max 0.22 m/s | max 0.02 m | mean 0.03 m, max 0.10 m | mean 0.08 m, max 0.32 m |
| 100 ms | max 0.45 m/s | max 0.05 m | mean 0.06 m, max 0.21 m | mean 0.16 m, max 0.63 m |
| 200 ms | max 0.90 m/s | max 0.09 m | mean 0.11 m, max 0.41 m | mean 0.31 m, max 1.26 m |

## Acceptance criteria

- [x] A client measures its round trip to the host without a new message:
      the time from sending an input to the snapshot that processed it, less
      the time the host held it.
- [x] The client's world clock runs that round trip ahead of the received
      host clock, through the existing snap and slew.
- [x] The protocol version records any snapshot change.
- [ ] Live two-machine check: on Big Wave Sets over a real network, a client's
      board rides the same crests the host shows for it, with less
      rubber-banding than before.

## Comments

2026-10-15 — Filed and implemented (Claude) at the owner's request.

Snapshot players carry `last_input_at_ms`, the host time their latest input
arrived (`PROTOCOL_VERSION` 13). `LocalInputSource` remembers when it sent
each of its last 64 inputs; when a snapshot shows a newer
`last_processed_input`, the sample is now − sent − (snapshot time −
`last_input_at_ms`). Samples over 1 s are dropped, and the estimate is an
exponential average (0.1 per sample) in `round_trip_seconds`, reset when the
source is reactivated. `NetworkGameplayBridge._follow_host_world` passes it
to `WindField.apply_host_state(state, lead_seconds)`, which follows
host time + lead with the same 0.5 s snap and 5 ms slew.

Why a whole round trip, not half: half would match the host's clock "now",
but the host simulates the client's input when it arrives, half a round trip
later still. Leading by the round trip puts each predicted input on the wind
and waves the host will simulate it on. Remote riders and pickups still show
snapshot positions, which are older; that is unchanged.

Verification (Godot 4.7.2): `local_input_source_test` measures a 100 ms trip
with 20 ms of host hold, ignores repeat snapshots of a measured input,
averages a slower trip, and resets on a new session. `native_game_server_test`
checks a client runs the given lead ahead of the host clock.
`network_contract_test` and `wind_shift_test` pass.

Human check: the live criterion above, alongside
[playtest 02 §5](../../playtests/issues/02-big-wave-sets-session.md). Over LAN
the round trip is a few milliseconds, so the difference only shows on a slower
link.
