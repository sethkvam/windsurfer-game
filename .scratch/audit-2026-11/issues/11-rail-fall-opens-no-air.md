# 11: Treat a rail fall as a fall, not a new air

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

An unclean rail exit clears `intentional_air` but keeps `_dry_time`, so one tick later the rider counts as launched: a new trick opens and the splash can score a clean landing.

## Acceptance criteria

- [x] A test drops a rider off a rail by losing balance: no air or trick opens before the board touches water, and no clean landing scores; it failed before the fix.
- [x] A clean pop off a rail still carries the air and the trick chain.
- [x] `validate.sh` passes, including `trick_trial.gd` and the rig input replay.

## Comments
2026-11-23 — Fixed in `godot/player/rider_sim.gd`. Reproduced first: after a balance loss the next tick's launch check (`not intentional_air and _dry_time > 0.22` and well above the water) opened a "launch" air, a held A/D spun the board (60 deg in one probe), and once the 0.18 s cooldown ran out the same rail took the falling rider back (up to 4 grinds), whose later clean exit scored a clean landing.

The sim had no state for "left its support by falling", so the fall looked like a launch off a crest. Added `RiderSim._falling_from_rail` (bool): set by an unclean grind exit, cleared when the board touches the water, on recovery and on reset. While it is set, no launch air opens and no rail acquires the board; `intentional_air` stays false, so the splash scores no clean landing. Decision: a grind is a trick, so "no trick opens until the water" also bars the rail from retaking a falling rider.

Evidence: `rider_sim_test` `_test_rail_exits` rides a rail 1.4 m above the water through the sim. Before: "a rail fall opens no air or trick before the water (1 opened, spin 0 deg)", "a falling rider is not taken back by the rail (2 grinds)", "a rail fall's splash scores nothing (1 clean landings, score 83)". After: passes, and the clean-pop half (one air opened with takeoff "rail", one clean landing, grind banked) passed before and after. `trick_system_test`, `grind_rail_course_test`, `rider_event_dispatch_test`, `test_wind_surfer`, `rider_stance_test`, `rider_balance_test`, `trick_trial.gd` (6 cases) and the rig input replay subset (`invariant_errors: []`) pass.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
