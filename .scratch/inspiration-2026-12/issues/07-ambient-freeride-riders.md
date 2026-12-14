# 07: Ambient riders in solo Freeride

State: open
Status: needs-triage
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), the distant sails in Windline's free ride

## What to build

Put a few bot riders in solo Freeride. They reach back and forth across the
arena, unarmed, so the water has life and the player meets wind shadow
outside a race.

## Context

Windline shows other sails in the distance during free ride.

Solo Freeride has one rider. Bots sail in Gale Run, Storm Crown and Warboard
through `NativeGameServer` (`reconcile_solo_bot`,
`godot/gameplay/native_game_server.gd`). Inside a hold area `BotPilot`
already reaches across the wind through the centre and turns at each end of
a leg (`godot/gameplay/bot_pilot.gd`, `_aim_point`).

Each bot runs the full `RiderSim`, and `godot/tools/measure_host_rider_cost.gd`
measures what one costs. Every sail casts a wind shadow. Online free sailing
has weapons live outside the sanctuary.

## Open questions

- How many riders, and whether the count follows the graphics tier.
- Whether solo Freeride runs them through the local room that the match
  modes use, or through a lighter local path.
- Whether they are on by default.

## Acceptance criteria

- [ ] Solo Freeride has ambient riders reaching across the arena on varied
      kits and liveries.
- [ ] They carry no weapons, cannot be targeted and score nothing.
- [ ] They keep clear of the launch area and of the player's line.
- [ ] They cast and feel wind shadow, and the player's trick scoring is
      unchanged.
- [ ] A setting turns them off. The closing note states the measured cost per
      rider.
- [ ] Time trials, the Daily Circuit and Skill trials stay solo.
- [ ] Owner check: the arena feels alive and uncrowded.

## Comments
