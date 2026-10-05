# 33: Show remote riders' sail size (A33)

State: open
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

- [ ] Carry each rider's sail size in snapshots (protocol bump) and scale the
      remote rider's canopy from it.
- [ ] Extend `network_contract_test` / `multiplayer_session_test` to cover it.

## Comments
