# 33: Show remote riders' sail size (A33)

State: closed
Status: ready-for-agent
Category: bug
Created: 2026-10-05
Source: [A19 sail size](19-later-feature-ideas.md)

## What to build

Remote riders' canopies should show the sail size they actually sail with.

## Context

Each input carries `sail_size`, so the host simulates every remote rider with
its own sail area. Snapshots don't carry the size, though, so every client
draws remote riders with the 6.2 m² canopy. Only the look is affected. The
local rider's canopy scales correctly.

## Acceptance criteria

- [x] Carry each rider's sail size in snapshots (protocol bump) and scale the
      remote rider's canopy from it.
- [x] Extend `network_contract_test` / `multiplayer_session_test` to cover it.

## Comments

**2026-10-05 (agent):** Built and closed.

- `NetworkContract.make_player` now includes `sail_size` (default 1, the
  6.2 m² sail), and `PROTOCOL_VERSION` is 7. `NativeGameServer.handle_command`
  copies each accepted input's `sail_size` onto the player. This covers the
  host's own rider too, because its input also goes through the room. Bots
  stay on the default sail.
- `RemoteRider` reads the size from each snapshot, clamped to the known
  sizes, and scales the hero's `SailRig` with the same code the local rider
  uses. That code now lives in two static helpers on `RiderPresentation`:
  `sail_part_transforms()` and `scale_sail_parts()`. `set_sail_area()` calls
  them, so the local rider's behaviour is unchanged.
- Tests: `network_contract_test` checks the default size in a snapshot.
  `native_game_server_test` checks that a snapshot carries the input's size.
  `multiplayer_session_test` checks that a remote rider on the 7.8 m² sail
  shows a canopy taller by sqrt(7.8 / 6.2), and that the default size restores
  it. `rider_presentation_test` still passes. Full suite: 66 tests passed in
  46.5 s. The rig input replay (sea 2, subset) finished in 1.6 s with no
  invariant errors, and a 30-frame main-scene smoke run was clean.
- No human check is needed. The canopy scaling is the one the local rider
  already shows.
