# 18: Improve real-physics bots (A18)

Legacy ID: A18
State: open
Status: ready-for-human
Category: enhancement
Finding: Ideas
Original status: Open (after A10)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Real-physics bots

## Blocked by

- [A10: Run shared rider physics on the host](10-host-rider-physics.md) — closed at migration.

## Context

The F1 resolution for A10 already records bots using the shared rider physics, an upwind tack strategy, and a no-headway restart. It explicitly leaves better bots to A18. Confirm the remaining improvement scope during triage.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: scope is (1) bots that round course marks and gybe downwind instead of only tacking upwind, (2) bots that steer around islands and the reef, and (3) a way out of irons. Each is checked with a headless bot probe on `NativeGameServer`.

### 2026-10-05 — bots sail the objective (Claude)

**Built.** Bot steering moved out of `NativeGameServer` into
`gameplay/bot_pilot.gd` (`BotPilot`, one per bot). Bots still send only the
input-command axes a player sends (steer, sail, boost); the 6 s no-headway
restart stays as the last resort and now measures headway from how far the
board actually moved, so a bot pinned on a pillar counts as stalled.

- **Objective.** `ModeAuthority.bot_objective()` gives the next Gale Run
  checkpoint (from the course route the host already gets from
  `CourseDirector.get_checkpoint_route()`) or the Storm Crown zone. With no
  activity, bots reach back and forth across the wind through the spawn
  (previously they chased a point circling at ~15 m/s). In an area to hold
  (crown zone, spawn water) they reach across the wind and turn at each end,
  never ending a leg close inshore.
- **Points of sail.** Close-hauled at 72–78° with tacks (20° hysteresis)
  for upwind marks; straight at reaches and runs. The A18 polar on Flat Water
  shows every downwind angle from 130° to a dead run makes the same ~8.7 m/s
  of progress, so bots do not zig-zag downwind. Turns pass through the wind
  only as a tack (between upwind headings, above 4 m/s); otherwise the bot
  bears away through a gybe. Hard turns use steer 0.7: a tack probe from
  75°/90° at 13–17 m/s completed 4/4 at 0.7, wiped out from close-hauled at
  0.5 and stalled 3/4 at full lock.
- **Islands and reef.** `GameConfig.ISLANDS` (collision radius 0.88 ×
  waterline) plus 7 m: the heading bends onto the tangent of the first island
  in the lookahead, a tack leg that runs into land or the boundary within
  `speed × 4 s + 20 m` switches tacks early, and a wide bear-away turn swings
  away from land or reef within 45 m. Destinations stay 30 m inside the reef.
  With a collision body, the chosen heading is also swept with the engine's
  `PhysicsBody3D.test_move` for gate pillars and ramps (up to 60° either side).
- **Out of irons.** Within 50° of the wind under 2 m/s, the bot pushes the
  sail out and steers full lock to the side the bow already points. Probe
  from dead head to wind: 2.4–3.2 s to 70° off the wind, against 6.8–8.7 s on
  steer alone (old bots used half lock, ~9 s, so the 6 s restart usually
  fired first).
- **Imperfect on purpose.** Decisions every 0.35–0.5 s (per-bot), 0–6° wide
  of the close-hauled angle, ±4° heading wander. Everything derives from the
  bot's index, the room clock and the rider state; the test checks a rerun is
  identical.

**Evidence.** Bot probe (`godot/.godot/bot_probe.gd`, git-ignored): loads
`main.tscn`, builds the server with the live wind field, rails and island/reef
collision bodies, runs 4 bots at 60 Hz; counts contact onsets with island,
reef and other bodies, time with no headway, time in irons (under 0.5 m/s and
within 55°) and restarts. Before = `main` at 5894e6b, after = this branch.

| 4 bots | Gale Run 180 s | Freeride 180 s | Storm Crown 120 s |
| --- | --- | --- | --- |
| Gates reached (of 7) | 2,2,2,2 → 4,4,4,4 | – | – |
| Island hits /bot-min | 2.75 → 0.58 | 0.92 → 0 | 4.75 → 0.25 |
| Reef hits /bot-min | 0.83 → 0 | 0.92 → 0 | 0.75 → 0.62 |
| In irons (bot-s) | 70.4 → 35.5 | 74.7 → 40.3 | 116.3 → 53.5 |
| Restarts | 10 → 2 | 11 → 4 | 2 → 1 |

With 7 bots for 240 s every bot rounds all 7 Windward Circuit gates in order
with no missed-gate penalty, finishing in 169–238 s (the in-game limit is
105 s, so a player beats them). Storm Crown is dominated by its own gust and
wave knockbacks (59 wipeouts per 4 bots in 120 s before, 37–49 after);
total score was 1528 before and 1239 after in one run each, so bots are not
better at holding the zone yet, only no longer wrecking on EastIslet.

**Host cost** (`tools/measure_host_rider_cost.gd`, 1 peer + 7 bots, 1200
ticks), on this machine today, interleaved: this branch 3.70 / 3.81 / 3.26 ms
mean, `main` 3.76 / 3.79 ms. No measurable bot cost; both are above the
~2.3 ms A27 recorded because the machine is busier, and below the 4 ms
budget on average (p95 ~5 ms on both).

**Test.** `tests/bot_strategy_test.gd` (6.9 s): turn direction (gybe between
downwind headings, tack at speed, gybe when too slow to tack); a bot rounds a
downwind mark then a dead-upwind mark behind HomeIsland in order in 112 s,
never closer than 17 m to the island's edge, no restart, identical on a rerun;
from head to wind it clears 70° in 2.7 s and makes 5.6 m/s by 5 s. On `main`
the bot ignores the marks and takes ~9 s to bear away.

**Verified.** Full suite 67 tests in 50.3 s, all pass. Rig input replay
(subset, sea 2): 6 cases, no invariant errors, 1.6 s. `trick_trial`: PASS
6 cases in 1.7 s. Main scene smoke (`--quit-after 30`) clean.

**Caveats.**
- Remaining restarts (2–4 per 4 bots × 3 min) are riders stalled well off
  the wind: mid mast-route with no grip, backwinded after a turn, or becalmed
  with the sheet eased. Filed as
  [34](34-riding-rider-stalls-off-the-wind.md).
- Tacks themselves are fragile in the sim: in a 240 s trace of one bot
  beating upwind, 4 of about 10 tacks still ended in a wipeout or a stall at
  steer 0.7; the irons escape then gets it going again.
- Bots stop for gate pillars only through `test_move`; a pillar clipped while
  turning still happens (~1 contact per bot-minute in Gale Run, mostly ramps).

`ready-for-human`: section 10 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md)
checks that Squall looks like a sailor and whether its difficulty is right.
