# 37: Stop a slow bot retrying the same failed tack

State: open
Status: needs-triage
Category: bug
Created: 2026-10-06
Source: found while fixing [A36](36-tack-entry-falls-backward.md)

## What happened

A bot beating at about 4 m/s can try the same tack over and over. In
`bot_strategy_test`'s HomeIsland Gale Run on the A36 branch, the bot spends
about 25 s (t = 50–76 s) west of HomeIsland at 2–5 m/s. It starts a tack
about every 4 s. Each one runs out after 3.5 s without crossing the wind, so
`RiderSim` cancels it, and the bot drifts about 70 m off its course. It never
has 6 s without headway, so `BotPilot.STALL_SECONDS` never restarts it. Then
it gybes round and finishes, but the run takes 112.8 s instead of 55.8 s on
`main` (the HomeIsland margin goes from 16.1 m to 9.0 m).

## Likely cause (not yet proven)

`BotPilot.turn_toward` treats a turn through the wind as a tack only at or
above `TACK_MIN_SPEED_MPS` (4 m/s). Below that it bears away the long way.
There is no hysteresis. A bot hovering around 4 m/s starts a tack and slows
in the turn. The steering then flips to bearing away, and the tack never
crosses. The bot picks up speed again and repeats the attempt.

## Notes

- The run is chaotic. `main` takes the same path until t ≈ 46 s. A36 changes
  the rider's lean, and with it the drawn rig rake, by a few hundredths, so
  one tack lands slightly differently and the bot ends up in this loop. The
  loop itself is `BotPilot` behaviour and could happen on `main` too.
- To reproduce: run `bot_strategy_test` on the A36 branch and trace
  `RiderSim` `maneuver_started` events and the bot's `_heading` every 2 s.

## Acceptance criteria

- [ ] A slow bot that cannot carry a tack through the wind bears away
      instead of retrying it for more than one attempt.
- [ ] `bot_strategy_test` stays green.
