# 36: Stop a hiked-out rider falling backward as a tack begins

State: open
Status: ready-for-human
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

- [x] A headless probe reproduces the fall at tack entry.
- [x] Tack-probe "Fell backward" drops, with no new catapults and with bot
      probe restarts no higher than before.

## Comments

2026-10-05 — Triage (lead): ready for an agent. The first direction is a plain bug: the backed sail pushes the rider through hands that are off the boom. Fix that first and keep the change small. Anything found after this goes to the owner's playtest instead of another chained fix.

### 2026-10-06 — fix (Claude)

**Reproduced.** A new probe (`godot/.godot/entry_probe.gd`, git-ignored)
sails one `RiderSim` for 10 s at 55°, 70° or 85° off a steady 12–16 m/s wind
(sea state 2), then tacks the way a player does onto 50° off. It covers both
tacks, all three realism levels and steering limits 0.6 and 1.0: 170 tacks,
84 of them with the rider hanging past 25°. On `main` 15 end in "Fell
backward" at route stage 1–2, all from a hang of 20–54°. Traced case
(Balanced, 17.5 m/s, 35° hang): route stage 1 eases the rig from 17° to its
0.45 rad hold in 0.1 s, so the pull drops from 455 N to under 50 N. At 35°
the rider is past what they can hold without pull (asin 0.53 ≈ 32° at
Balanced), so the lean creeps up. Then the backed sail pushes at −12 to
−144 N through hands that are mostly off the boom, and "Fell backward"
fires at 1.6 s.

**Step 1: the plain bug, measured alone.** Letting the sail load reach the
rider only through a gripping hand changed little: backward falls went from
15 to 14. Most riders were already past their unloaded limit when they let
go. It also broke something else. The stance keeps both hands off the boom
until the route ends (stage 6/0), so the full pull now arrived the moment a
hand took the new boom. The turn sweep went from 21 to 64 wipeouts, nearly all
of the new ones stage-0 catapults 5–7 s after the turn,, and the tack probe went from 0 to 14
catapults. A35's sheet-in had been absorbing the same phantom pull earlier in
the route.

**What I changed**

- `SailingDynamics.StepInput.rider_boom_hold` (0..1) scales the pull or
  push the rider feels through the boom. `RiderSim` moves it toward 1 while
  either hand grips (`RiderStance.hand_gripping`) and toward 0 when neither
  does, over `SHEET_IN_SECONDS` (0.6 s). Taking the boom after the walk round
  the mast, the load now builds instead of arriving at once. Letting go fades
  it over the same time. Dropping it instantly let a single-tick grip flicker
  at the end of the route drop a hanging rider in backward (the turn sweep
  got a new stage-0 "Fell backward"). The sail force itself is unchanged, so
  backing still helps the bow round (A34).
- `StepInput.rider_stepping` is set while the route is past stage 0. A
  walking rider's corrective strength is then the full weight moment instead
  of the 0.45–0.70 hanging strength. Physically, the strength cap models
  holding a lean with the feet planted where the rider hangs from the boom.
  Walking round the mast, they move their feet: route stage 1 steps 0.6 m out
  to the windward rail, under the weight, before walking forward. The stance
  already draws the rider upright for the whole route (`target_rotation` is
  zero for stage > 0), so the physics now matches what is shown. Outside the
  route nothing changes. A rider who loses pull while hanging (a lull, or a
  hand released past 58°) still falls in to windward.

**Evidence.** Before = `main` at 4d2ca34, from a temporary worktree.

- **Entry probe** (170 tacks): "Fell backward" 15 → 0, catapults 4 → 4,
  "Bailed landing" (chop, unrelated) 13 → 14. Clean tacks by realism:
  33 → 43 of 54, 45 → 49 of 56, 60 → 60 of 60. 53.9 s per sweep.
- **Tack probe** (4 bots beating 240 s, each tack classed 6 s after it
  starts): clean/wipeout/stall went from 35/7/9 of 51 to 53/0/7 of 60, so
  failures fell from 16/51 (31 %) to 7/60 (12 %). Backward falls in tacks
  went from 8 to 0. The run has one catapult outside any tack window (main:
  none).
- **A18 bot probe** (`main.tscn`, 4 bots × 180 s, Freeride and Gale Run at
  wind-clock offsets 0/37/91/150/223/301/400/517, so 16 runs). Main
  reproduced A35's baseline exactly: 10 restarts, 33 wipeouts (26 "Fell
  backward", 7 "Bailed landing"), 0 catapults, 205 s with no headway. Branch:
  1 restart, 2 wipeouts (both "Bailed landing"), 0 catapults, 57 s with no
  headway. The one restart (Gale Run, offset 223, t = 61 s) is a bot pinned
  in irons against an island, not a fall.
- **Turn sweep** (A35's 384 player-style turns, 13–17.5 m/s): 21 → 22
  wipeouts. Both tack-entry backward falls are gone. There are 3 more stage-0
  catapults 8.4–9.7 s after Accessible tacks (main already has 5 such late
  ones). I traced one: plain overpowered sailing 4 s after the route ended
  (1200 N of sail force, 617 N through the hands at 13 m/s). That is A32's
  class, not the turn.
- **Tack timing and exit speed** (turn matrix, 48 full-steer tacks and gybes
  at 11 and 14.5 m/s, all realism levels): manoeuvre time is identical, and
  route time is within ±0.04 s. Speed 3 s after the manoeuvre and 10 s after
  the turn is within 0.2 m/s (≤ 3 %). No wipeouts either side.
- **`bot_strategy_test`:** passes. HomeIsland margin 16.1 → 9.0 m, and the
  run now takes 112.8 s instead of 55.8 s (deterministic, no restart). The run
  matches `main` until t ≈ 46 s. One tack then lands slightly differently, and
  the bot spends about 25 s retrying a tack at 2–5 m/s that never crosses the
  wind. I filed that as [37](37-bot-slow-tack-loop.md) rather than fixing it
  here.

**Regression.** `rider_stance_test._test_hiked_tack_entry_comes_upright`
covers three riders who sail 10 s at 55° off and then tack hard: Accessible
at 13 m/s on both tacks, and Balanced at 15 m/s. Each hangs 41–44° when the
tack starts. Within 6 s there must be no wipeout and the route must reach
stage 3. On `main` all three fail with "Fell backward at route stage 1".
`rider_stance_test` now takes 6.8 s.

**Verified.** Full suite: 67 tests in 57.1 s, all pass. `rider_stance_test`:
presented and headless riders are identical (209 contact-blocked ticks).
Rig input replay (subset, sea 2): 6 cases, no invariant errors, 2.1 s.
`trick_trial`: PASS, 6 cases in 2.26 s. Main-scene smoke (`--quit-after
30`): clean.

**Caveats**

- In stages 1–2 the stance sometimes counts one hand as still on the old
  boom near the mast. That hand still carries the backed sail's push, but the
  walking rider now steps against it.
- After letting go, the boom load takes 0.6 s to fade rather than vanishing
  at once. That is a concession to the stance's grip flicker (see above).
- Taking the new boom now loads the rider over 0.6 s after the route ends.
  Before, the phantom pull through empty hands had loaded them during
  stages 3–5. This needs hands on the controls.

`ready-for-human`: the A36 check in section 3 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
Tack hard from a hiked-out close reach in 12–14 m/s. The rider should step
back and walk round with no backward fall, and the pull on the new boom should
build naturally.
