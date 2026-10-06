# 37: Stop a slow bot retrying the same failed tack

State: closed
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

- [x] A slow bot that cannot carry a tack through the wind bears away
      instead of retrying it for more than one attempt. (Away from land.
      Near land the "swing away" branch can still turn the bear-away back
      into a tack: filed as [38](38-bot-tacks-into-land-loop.md).)
- [x] `bot_strategy_test` stays green.

## Comments

### 2026-10-06 — fixed (agent)

**Cause.** The TACK_MIN_SPEED_MPS guess was only part of it. A trace of
`_tack_side` in `bot_strategy_test` showed the beat side flipping mid-tack
(t = 30.7 → 31.5 s and 45.4 → 48.0 s). The second flip is the one that
stranded the bot. There were three causes:

1. **Island tangent flips.** `_clear_bearing` bends the bearing onto the
   tangent "on the side it already passes", taken from the sign of a cross
   product. The mark sits behind HomeIsland, so a bot beating up the line
   through the island's centre crossed that line on every leg. Each crossing
   moved the bent bearing ~40° to the other side of the wind (about
   `asin(31.6/50)` at 50 m), more than `TACK_HYSTERESIS_RAD`, and the
   destination called the other tack.
2. **No commitment to a tack.** The destination rule could undo a tack
   0.7–2.5 s after choosing it, while the board was still head to wind. At
   45.4 s the land early-tack turned the bot away from HomeIsland. At 48.0 s
   it had slowed to 4 m/s mid-tack, the island no longer blocked the
   shorter `tack_reach`, and the destination called the bot back. The bot
   stopped on the wrong side of the wind.
3. **No hysteresis on TACK_MIN_SPEED_MPS** (the issue's guess). Once
   stranded at 2–5 m/s, the bot bore away, reached 4 m/s, turned back into a
   tack, slowed, and repeated (t = 55–76 s).

**Fix** (`godot/gameplay/bot_pilot.gd`):

- The bearing keeps the passing side it chose for an island while that
  island stays in the way (`_pass_island`, `_pass_side`).
- A tack the bot picks is held for `MIN_TACK_LEG_SECONDS` (6 s) before the
  destination may call the other one. Land or reef ahead still turns the bot
  at once (the early-tack rule ignores the hold).
- Once `turn_toward` bears away round downwind because the board is too slow
  to tack, the bot keeps bearing away (`_bearing_away`) until the rest of the
  turn no longer passes the wind.

**Evidence.** Baselines are `main` at ec81714, from a temporary worktree.

- `bot_strategy_test`: 112.8 s → **61.1 s**, HomeIsland margin 9.0 →
  **7.6 m**, no restart, identical on the rerun (`main` before A36: 55.8 s /
  16.1 m on a different chaotic path). The bot now changes tack side 4
  times instead of 9, and none of the changes reverses a tack in progress.
- A18 bot probe (`main.tscn`, 4 bots × 180 s, Freeride and Gale Run at
  offsets 0/37/91/150/223/301/400/517, so 16 runs). `main`: 1 restart,
  2 wipeouts, 57 s with no headway, island/reef hits 49/16. Branch:
  **0 restarts**, 3 wipeouts (all "Bailed landing", freeride), 36 s with no
  headway, island/reef hits 27/5. Gale Run: 25 of 32 bots finish on both;
  gates 208 vs 205. A counter added to the probe shows how often a bot starts
  a tack within 5 s of one that ran out without completing: 193 → 91 (of
  516 / 460 tacks started). Tacks that ran out: 240 → 150.
- Tack probe (4 bots beating 240 s, each tack classed 6 s in): 7/60 fail on
  both (`main` 53/0/7, branch 53/0/7). Retries 9 → 3, tacks running out
  22 → 13. One bot was trapped downwind of HomeIsland for ~120 s and scored 2
  marks (18 vs 24 in total). With 8 bots: failures 14/117 → 9/118, retries
  20 → 4, marks 46 → 45.
- Full suite: 67 tests in 51.4 s, all pass. Rig input replay (subset,
  sea 2): 6 cases, no invariant errors, 1.65 s. `trick_trial`: PASS, 6 cases
  in 1.74 s. Main-scene smoke (`--quit-after 30`): clean.

**Tried and dropped** (each measured on the same 8 Gale Run offsets):

- Committing every wide turn, or every bear-away, until it is nearly done:
  retries fell to 10–15, but only 14–20 of 32 bots finished.
- Starting the 6 s hold only once the board is on its new tack: this fixed
  the tack-probe trap but only 20 of 32 finished.
- Using the bear-away latch in the "swing away from land" branch as well:
  bots chattered at a ±180° heading error and two sailed off the map.

**Caveats.** The remaining retries come mostly from the "swing away from
land" branch in `input_for`. It turns a slow bear-away near land back into a
tack at 4 m/s. That branch and the HomeIsland trap are filed as
[38](38-bot-tacks-into-land-loop.md). Bot runs are chaotic, so single-run
numbers move a lot with any change. The 16-run totals are the better guide.

