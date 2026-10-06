# 36: Stop a hiked-out rider falling backward as a tack begins

State: open
Status: ready-for-agent
Category: bug
Created: 2026-10-05
Source: found while fixing [A35](35-turn-catapults-mid-route.md)

## What to build

A rider hanging out on the boom at speed who starts a tack should come upright
and walk to the mast. They should not fall backward into the water as the
sail luffs and backs at the start of the tack.

## Context

With A35's catapults gone, "Fell backward" in route stages 1–2 of a tack is
the main way bot tacks fail and the main source of bot restarts.

- **Tack probe** (4 bots beating 240 s, see A34/A35): 8 of 51 tacks end in
  "Fell backward" (6 bots: 9 of 79). It was 5 of 51 before A35. Faster,
  hiked-out tack entries are now more common because those bots no longer
  catapult earlier.
- **A18 bot probe** (`main.tscn`, 4 bots × 180 s, 16 runs): most of the 10
  restarts follow such a fall. The rider recovers in irons onto the sail's
  side, and the walk round plus the irons escape takes longer than
  `BotPilot.STALL_SECONDS` (A34's known 5.5–6 s case).

Traced mechanism (bot probe, gale, wind-clock offset 223, bot-4 at
t = 128–131 s): the rider planes at 20 m/s with lean +37° and 470 N through
the hands. As the tack starts, route stage 1 swings the rig out to its
0.45 rad hold, so the sail luffs and then backs. The pull drops to about
−100 N (pushing the rider away). In `SailingDynamics._update_rider_balance`,
corrective strength is 0.45–0.70 of the weight moment (Accessible: 0.635).
Above about asin(0.635) ≈ 39°, the rider cannot bring their weight back
without pull, even when the backed sail is not pushing. Simulation's 0.47
gives about 28°. So the lean grows from 28° to 80° in about 2 s, and
"Fell backward" fires at stage 2–3.

## Possible directions (to be confirmed by a probe)

- Count only the load through a hand that is actually on the boom (the
  stance shows neither hand gripping from stage 1–2). At present the backed
  sail pushes the rider at the mast through the hands they have let go.
- Let a rider with no pull come upright by bending and stepping. Do not cap
  that recovery at the same strength as resisting the boom.
- Have the rider come upright as the tack begins, before the sail depowers.

A34 found that flagging the *sail force* during tacks hurts bots (backing
helps the bow round). This issue concerns only the rider's balance.

## Acceptance criteria

- [ ] A headless probe reproduces the fall at tack entry.
- [ ] Tack-probe "Fell backward" drops, with no new catapults and with bot
      probe restarts no higher than before.

## Comments

2026-10-05 — Triage (lead): ready for an agent. The first direction is a plain bug: the backed sail pushes the rider through hands that are off the boom. Fix that first and keep the change small. Anything found after this goes to the owner's playtest instead of another chained fix.
