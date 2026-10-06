# 35: Stop riders being catapulted as the sail comes across in a turn

State: open
Status: ready-for-agent
Category: bug
Created: 2026-10-05
Source: found while fixing [A34](34-riding-rider-stalls-off-the-wind.md)

## What to build

When the sail swings onto the new side in a tack, a gybe or a walk round the
mast, the rider should take up its pull and sail on. They should not be
pulled forward over the boom while still walking back from the front of the
mast.

## Context

A18 saw about 4 in 10 bot tacks end in a wipeout or a stall. A34 removed the
part caused by a backed sail held powered on the old side ("Fell backward").
What is left is mostly catapults:

- **Tack probe:** 4 bots beat for 240 s between a dead-upwind and a downwind
  mark on the server's own wind. Each tack is classed 6 s after it starts. On
  the A34 branch, 22 of 51 tacks fail (14 wipeouts, 8 stalls), against 25 of
  46 on `main`. Of the wipeouts, 11 are catapults and 5 are falls backward.
- **Bot probe:** on `main.tscn`, 4 bots × 180 s, 6 runs. 20 of the 22
  catapults happen at route stages 3–5 with no tack or gybe in progress, just
  after a turn (one more is at stage 6, one at stage 0). In the traced cases
  the board makes 11–14 m/s with the sheet at 26–33° and 1000–1250 N on the
  sail. The rider stands 0.2–0.6 m outboard and forward of their sailing
  spot, with neither hand on the boom.

Likely mechanism, not yet proven: `SailingDynamics._update_rider_balance`
resets the rider's lean to 0 when the sail changes sides ("they have stepped
around the mast, upright"). The full sail force then arrives at once, at
planing speed with the sheet tight. About 600 N through the hands at 1.35 m
is more than the corrective strength (0.45–0.70 of the weight moment), so the
lean passes −30° and `Catapulted` fires. Meanwhile the route keeps the rider
forward and outboard (stages 3–5 take about 2 s), with no hand on the boom
and no counterbalance fit, because that needs stage 0.

Possible directions, to be confirmed by a probe:

- Ease the sail in over a short ramp after it comes across. A34 added
  `RiderSim.sail_sheeting` for the walk to the mast.
- Start the new side's lean from the hang the force needs, not 0.
- Count a rider forward of the mast as unable to take the full pull.

Tack falls backward (5 of 51) happen in stages 1–2 of a tack, with the sail
backed on its old side. A34 deliberately left manoeuvres alone: backing the
sail helps the bow round, and flagging it during tacks raised bot wipeouts
from 32 to 47.

## Acceptance criteria

- [ ] A headless probe shows what pulls the rider forward at stages 3–5.
- [ ] Bot tacks and gybes fail less often in the tack probe, with no new
      restarts in the A18 bot probe.
- [ ] `rider_stance_test` (presented == headless), the rig input replay and
      `trick_trial` stay green.

## Comments

2026-10-05 — Triage (lead): ready for an agent. Players tack constantly, so a catapult just after the sail comes across matters more than bot statistics. Fix it in the shared sim and keep the probes as the evidence.
