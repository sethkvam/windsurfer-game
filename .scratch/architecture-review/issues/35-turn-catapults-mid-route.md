# 35: Stop riders being catapulted as the sail comes across in a turn

State: open
Status: ready-for-human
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

- [x] A headless probe shows what pulls the rider forward at stages 3–5.
- [x] Bot tacks and gybes fail less often in the tack probe. Restarts in the
      A18 bot probe: see the comment. 6 → 10 over 16 runs, and none of the
      traced restarts involve this change.
- [x] `rider_stance_test` (presented == headless), the rig input replay and
      `trick_trial` stay green.

## Comments

2026-10-05 — Triage (lead): ready for an agent. Players tack constantly, so a catapult just after the sail comes across matters more than bot statistics. Fix it in the shared sim and keep the probes as the evidence.

### 2026-10-05 — fix (Claude)

**Mechanism, proven.** I used two probes, both git-ignored in `godot/.godot/`:

- A turn probe (`turn_probe.gd`). One `RiderSim` sails for 8 s in a steady
  `WindField` (sea state 2). It then steers like a player onto the other tack
  or gybe, with the stick held over until near the new heading.
- The A18 bot probe, with a 3 s trace before each wipeout.

They agree. In a tack, route stages 1–2 hold the rig on its old side, so the
rig only comes across at stage 3. That happens either after the manoeuvre has
ended or while it is still running. A34's flag rule does not apply then: it
covers stages 1–2 and runs outside manoeuvres only. So `sail_sheeting` is
still 1.0. The tick the rig passes 8°, `_update_rider_balance` resets the
lean to 0, and the full pull arrives at once. One traced case (Balanced,
16 m/s, tack onto 75°) had 359 N through the hands at 1.35 m, which is
485 N·m. That is more than the rider's 0.635 × 804 N·m strength. The lean then
ran 0° → −29° in 0.75 s and "Catapulted" fired at stage 4. The bot traces show
the same pattern at 443–507 N and 1000–1100 N of total sail force.

**Fix.** When the sail swings onto the rider's new side, the rider takes the
boom eased and sheets in over the existing `SHEET_IN_SECONDS` (0.6 s). On that
tick, `RiderSim` sets `sail_sheeting` to 0. The side test now lives in one
helper, `SailingDynamics.rider_side_for`, which the balance code also uses.
That keeps the reset and the ramp on the same tick. The lean then follows
the pull as it builds, and in the traced case the rider reaches +18° hang
at full sheet. Backing during stages 1–2 of a manoeuvre is unchanged (A34).

**Evidence.** Before = `main` at b245068. Where an A/B needed more runs, I used
a temporary switch on the same branch (since removed). Its "off" runs matched
`main` exactly: the tack probe gave 29/14/8 on both.

- **Turn sweep** (384 player-style turns: 13–17.5 m/s, steering limits
  0.5–1.0, all three realism levels, both tacks, two exits): wipeouts went
  from 57 to 21. Catapults at route stages 3–6 went from 37 to 1, and that
  one comes 9.75 s after the turn. What is left is unrelated and the same as
  before: 8 riders already overpowered before turning at 17.5 m/s,
  6 "Bailed landing", 2 "Fell backward", and 4 stage-0 catapults 8–10 s
  later. Those 4 come from chop: the rider is briefly airborne, the airborne
  branch relaxes the lean toward 0, and the rider lands under full pull.
- **Tack completion and exit speed** (full-steer turns at 11 and 14.5 m/s,
  both tacks; tack onto 50°/75°, gybe onto 135°/100°). For Balanced and
  Simulation, the time for the manoeuvre to complete and for the route to
  finish is unchanged to ±0.03 s (tack 2.19–4.35 s, gybe 1.43–1.51 s).
  Speed 10 s after the turn is within 3 %. Speed 3 s after completion is
  within 10 %. The worst cases are Balanced tack onto 75°, 7.3 → 6.6 m/s,
  and Simulation gybe onto 100°, 7.3 → 6.8 m/s. These turns did not
  catapult before either; at these winds the change only costs those few
  tenths.
- **Tack probe** (bots beat for 240 s; each tack classed 6 s after it
  starts). 4 bots: clean/wipeout/stall went from 29/14/8 to 35/7/9, so
  failures fell from 22/51 to 16/51. Catapults went from 11 to 0, and
  "Fell backward" from 5 to 8. 6 bots: 44/20/10 → 58/8/13, failures 30/74
  → 21/79, catapults 19 → 0, "Fell backward" 6 → 9.
- **A18 bot probe** (`main.tscn`, 4 bots × 180 s, Freeride and Gale Run,
  wind-clock offsets 0/37/91/150/223/301/400/517, so 16 runs). Restarts
  went from 6 to 10, wipeouts from 54 to 33, catapults from 28 to 0, and
  seconds with no headway from 234 to 205. A34's own six runs went from
  4/32/128 to 5/14/81. I traced every restart after the fix. None involve
  the sheet-in. They are A34's known kinds: a bot that fell backward at
  tack entry and recovered in irons (walk plus escape is about 6 s), or a
  board becalmed on a beam reach with the sheet eased to 74–76°. Both kinds
  occur on `main` too. 6 vs 10 is within run-to-run noise. But "Fell
  backward" at tack entry now dominates both the tack failures and the
  restarts. That is filed as [36](36-tack-entry-falls-backward.md).
- **`bot_strategy_test`:** the HomeIsland margin moved from 2.9 m to 16.1 m.
  The bot rounds both marks in 55.8 s with no restart, the same on a rerun.
  As A34 noted, the run is chaotic, but it is not near contact now.

**Regression.** `rider_stance_test._test_turn_sails_away_after_the_sail_comes_across`
runs two cases in 16 m/s on both tacks: a Balanced tack from 50° onto 75°
(steering limit 0.8) and a Simulation gybe from 135° onto 80°. Within 10 s
each rider must turn, have no wipeout, finish the route and be sailing at
over 6 m/s. With the sheet-in switched off, all 4 fail: "Catapulted" at
route stages 4–5. `rider_stance_test` now takes 5.9 s.

**Verified.** Full suite: 67 tests in 50.3 s, all pass. `rider_stance_test`:
presented and headless riders are identical. Rig input replay (subset,
sea 2): 6 cases, no invariant errors, 1.6 s. `trick_trial`: PASS, 6 cases in
1.70 s. Main-scene smoke (`--quit-after 30`): clean.

**Caveats**

- For about 0.6 s after the sail comes across it delivers less force. The
  sail's camber follows the force, so it should read as the rider sheeting
  in, but that needs eyes and hands.
- Not fixed here: the stage-0 catapults after a brief airborne hop on chop
  (described above), which is rare in the bot probe. Also not fixed: tack-entry
  backward falls ([36](36-tack-entry-falls-backward.md)).

`ready-for-human`: the A35 check in section 3 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
Tack and gybe at speed in 14–20 m/s. The sail should ease as it comes across
and fill within about half a second, with no catapult over the boom and no
sluggish feel.
