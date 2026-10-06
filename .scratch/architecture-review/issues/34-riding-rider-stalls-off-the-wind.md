# 34: Keep a riding rider from stalling or sailing backward off the wind (A34)

State: open
Status: ready-for-human
Category: bug
Created: 2026-10-05
Source: found while improving bots ([A18](18-real-physics-bots.md))

## What to build

A rider who is upright, not wiped out and pointed 55–95° off the wind should
make headway. They should not sit still or sail backward for seconds with the
sail on the wrong side or the rider walking round the mast.

## Context

A18's bots now escape irons on their own (back the sail out, steer the bow
off), so the no-headway restart only fires when the board has stalled well off
the wind. In headless bot probes on the real main scene (Accessible realism,
Flat Water default wind, 4 bots), 2–4 restarts per 3 minutes remain. The rider
state 6 s into each stall falls into three groups:

- **Rig route never finishes.** `rig_contact.stage` 4–5, neither hand gripping,
  sail trimmed normally on the leeward side, 55–80° off the wind, board at
  0–3 m/s, often slightly backward. Related to
  [A28](28-luffing-route-loop.md), but it happens well off head to wind.
- **Backwinded after a turn.** `stable_wind_side` matches the wind side but the
  sail sits on the windward side (`sail_rotation_angle` about −12° to −19°
  with the wind from the left), sail drive negative (−116 to −289 N), board
  sailing backward at 4–9 m/s for the whole 6 s.
- **Becalmed on a reach.** Both hands gripping, sheet eased to 72–76°, sail
  drive 24–57 N at 60–90° off the wind, board under 0.6 m/s.

Reproduce with a `NativeGameServer` bot probe that loads `main.tscn` (see
`godot/tools/measure_host_rider_cost.gd`) and logs the rider when
`BotPilot._stalled_seconds` passes 4.5 s.

## Acceptance criteria

- [x] Each group is either fixed or shown to be what a real rider would do.
- [x] A headless regression puts a rider into the fixed state(s) and checks
      it makes headway within a few seconds with no reset.

## Comments

2026-10-05 — Triage (lead): ready for an agent. The backwinded group (board sailing backward at 4–9 m/s with the sail to windward) is something players can hit after any turn, so it comes first. Scheduled after Animation Lab 05–07, which touches the same stance and route code.

### 2026-10-05 — fix (Claude)

I traced every stall in the bot probe (`main.tscn`, Flat Water, 4 bots), logging
the rider every 0.25 s for 12 s before the restart. All three groups turned
out to be one event seen at different moments: the wind ends up on the other
side of the sail (after a recovery on the sail's side, a cancelled gybe, or a
gybe that finishes before the rider reaches the mast), and the walk round the
mast goes wrong.

**Causes**

1. **The route read the rig it was holding.** `RiderStance` asked
   `RigBodyContact.prepare` to change sides from `RiderSim.sail_rotation_angle`.
   That angle starts each tick from the accepted rig and eases only 12 % of
   the way toward where the wind puts the sail. So when the rider's body stops
   the boom (rig at −12°, wind wanting +76°), the request never passes the
   0.30 rad commit threshold and no route starts. That is the backwinded
   deadlock: drive −116 N, 5 m/s backward. During stages 1–2 the route's own
   hold (0.45 rad on the old side) also reads as a request. After a gybe this
   turned the route back to the old side, and the sail stayed aback.
2. **The route held a backed sail fully powered.** In stages 1–2 the rig is
   held at 0.45 rad on the old side while the rider walks to the mast with no
   hand on the boom. Once the wind is on the other side, that is a sail held
   aback at −150 to −360 N for 2–3 s. It drove the board backward at 4–7 m/s
   and often knocked the rider over backward (lean 65–75°).
3. **Group 1 (route stuck at stage 4–5).** In the traces this is mostly the
   tail of 2: the board is still recovering from going backward when the 6 s
   timer runs out. There is also a real pin. Walking back aft (stage 5), a boom
   sheeted in on the new side can stop the body about 0.13 m short of the
   outboard target. The route then never ends and the hands never take the
   boom. `rider_input_trials`' interruption case hit this once the other fixes
   changed its timing.
4. **Group 3 (becalmed, sheet 72–76°)** is the bot, not the rider. A board
   slowed by 1–2 drops under 2 m/s within 50° of the wind, so BotPilot's irons
   escape sends `sail: 1.0`. That eases the sheet to its 76° stop and backs
   the sail while the bow pivots, as a real rider backs out of irons. The 6 s
   timer was already running from the walk, so it fired just as the escape
   ended (escaping until 70°, then auto-trim needs about a second). With 1–2
   fixed, the eased-sheet tail no longer meets a long stall.

**Changes**

- `RiderSim` records `sail_target_angle`: where the wind and sheet put the
  sail before easing. `RiderStance` passes it to `prepare` through a new
  `Frame.sail_target_angle`. `NAN` keeps the old input for callers that pose
  the sail directly, such as tests and the Animation Lab. Between routes,
  a rig already swung further onto the target's side still counts. Without
  that, a tight sheet in irons (target 14°) would never commit, and the sail
  would press into a rider who had climbed on beside it.
- A28's "rig held, so no reversal" special case and the now-unused
  `route_from_maneuver` are removed. The target never sees the hold, and the
  A28 regression still passes.
- `SailingDynamics.StepInput.sail_sheeting` (0..1) blends the sail force
  toward a luffing sail, with no lift and only its feathered drag.
  `RiderSim` lets it go over 0.6 s while the route is at stage 1–2 outside a
  tack or gybe and the apparent wind is on the back of the held rig. It
  sheets back in over 0.6 s after that. Tacks and gybes are left alone:
  backing the sail there helps the bow round. Flagging it there too raised
  bot wipeouts and put the A18 island-margin test into contact (see below).
- Stage 5 finishes once the body is outboard on the exit side (> 0.30 m) and
  back beside the mast (body column aft of the mast foot), like A28's stage 6
  rule.

**Evidence.** Bot probe, 4 bots × 180 s on `main.tscn`. Seeds offset the wind
clock by 0/37/91 s. Before = `main` at 446c668 (temp worktree), after = this
branch. Format: restarts / wipeouts / seconds with no headway.

| | Freeride 0 | 37 | 91 | Gale Run 0 | 37 | 91 | Total |
| --- | --- | --- | --- | --- | --- | --- | --- |
| main | 3 / 25 / 109 | 3 / 9 / 45 | 2 / 4 / 23 | 1 / 17 / 59 | 2 / 6 / 32 | 1 / 5 / 33 | **12 / 66 / 302** |
| branch | 0 / 13 / 43 | 0 / 5 / 11 | 2 / 3 / 18 | 2 / 9 / 34 | 0 / 1 / 14 | 0 / 1 / 8 | **4 / 32 / 128** |

That is 2.0 → 0.7 restarts per 4 bots × 3 min. "Fell backward" wipeouts went
from 36 to 8, and catapults from 28 to 22 (20 of those 22 happen at route
stages 3–5). All four remaining restarts are a bot recovering in irons
(8–49° off the wind) onto the sail's side: the walk round plus the irons escape
takes 5.5–6 s, outside this issue's 55–95° scope. I also tried letting the
sail flag in tacks and gybes too. That gave 4 restarts, 47 wipeouts and 133 s
with no headway, and it put `bot_strategy_test`'s HomeIsland pass 1.4 m inside
contact, so I left manoeuvres alone.

**Tacks (the A18 4-in-10).** I measured them with a probe of 4 bots beating
240 s between a dead-upwind and a downwind mark on the server's own wind.
Each tack is classed 6 s after it starts: main 21 clean, 20 wipeouts, 5
stalls of 46 (54 % fail; 12 fell backward, 13 catapulted). Branch: 29 / 14 / 8
of 51 (43 %; 5 fell backward, 11 catapulted). The backward falls shared this
cause. Most remaining failures are catapults right after the sail swings
over, while the rider is still forward of the mast. That is a different cause,
filed as [35](35-turn-catapults-mid-route.md).

**Regression.** `rider_stance_test._test_backwinded_reach_sails_on`: a rider
on an 80° reach (Accessible and Simulation, both tacks, at rest and at
4 m/s) has the wind swing to 80° on the other side of the bow while steering
holds the heading. Within 10 s the rider must walk round and sail on: no
wipeout, never more than 2 m/s backward, under 5 s without headway, over
2 m/s at the end and route finished. On `main` all 8 cases fail (3.4–6.2 m/s
backward, up to 8.1 s without headway, 2 wipeouts). On the branch: at most
0.8 m/s backward and 3.6 s without headway (from rest), sailing at
9.8–14.4 m/s after 10 s. A wider sweep (60/80/100° off, all three realism
levels) stays within 1.5 m/s backward and 4.1 s, against up to 9.3 m/s and
10 s on `main`. `rider_stance_test` takes 5.0 s.

**Verified.** Full suite: 67 tests in 51.5 s, all pass. `rider_stance_test`:
presented and headless riders are identical, and the A24/A28 cases pass. Rig
input replay (subset, sea 2): 6 cases, no invariant errors, 2.1 s.
`trick_trial`: PASS, 6 cases in 2.2 s. Main-scene smoke (`--quit-after 30`):
clean.

**Caveats**

- The sail in stages 1–2 is still drawn at the held 0.45 rad while it flags.
  Its camber follows the force, so it should read as luffing, but that needs
  eyes.
- `bot_strategy_test`'s island margin is chaotic: 17.0 m on `main`, 2.9 m
  here. Any change to rider physics reroutes that run.
- Recovering in irons onto the sail's side now means a walk with the sail
  flagging (no backed-sail push), then the escape: about 5–6 s.

`ready-for-human`: the A34 check in section 3 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
After a catapult on a reach, the rider walks round with the sail flagging and
sails off within about 5 s, without being shoved backward.
