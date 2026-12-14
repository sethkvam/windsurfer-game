# 09: Keep the Storm Crown zone in open water

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The zone centre drifts to (138, 104), 172 m out, with a 34 m radius, while the reef sits at 169.5 m and bots are clamped to 124.6 m.

## Acceptance criteria

- [x] A test samples the zone over a full drift period and every point of the zone stays inside the reef and the bots' reach; it failed before the fix.
- [x] The bridge's zone marker uses `StormCrownAuthority.zone_at` instead of repeating its constants.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Moved the zone to open water south-east of the spawn: `ZONE_BASE` (57, 0.5, 87), swaying `ZONE_SWAY_ALONG` (-20, 0, 13) and `ZONE_SWAY_ACROSS` (2, 0, 3) on the same 13 s period and 0.7 ratio; the 34 m radius is unchanged. The bridge's ring now calls `StormCrownAuthority.zone_at` (and, like `zone_for`, holds the start position through the countdown).

Decision: every point of the zone stays inside `BotPilot.BOUNDARY_RADIUS_M` (145 m, the farthest bots aim, well inside the 162 m reef shelf) and outside the 52 m sanctuary, where riders cannot be shot or hit (the old path kept that too, at 79 m). That leaves the centre a band 86–111 m out, 25 m wide, so the drift became ±24 m along the band (as the old x drift) and ±3.6 m across it (the old z drift was ±18 m, which no placement fits). With its centre at most 110.3 m out, bots aim at the true centre (their clamp is 124.6 m).

Placement was searched against the islands, both courses' gates, the ramps, rails and pickups over ten drift periods: all of the zone stays 3.3 m clear of every island's waterline (East Islet is nearest); the centre's path keeps 14.1 m from the nearest gate (windward circuit gate 2), 17.3 m from Downwind Slalom's last gate and 24.4 m from the South Launch Ramp.

Evidence: new `mode_authority_test` check `_test_storm_zone_stays_in_open_water`. Before: `the Storm Crown zone reaches no farther than bots sail (206.4 m out, bots 145.0 m, reef 162.0 m)` and `never covers an island (-18.0 m clear)` failed. After: 144.3 m out, 66.4 m from centre (sanctuary 52), 3.3 m clear of islands; passes. A probe sailing the solo bot through a full round: before, 11.7 s of 45 s inside the zone (score 140.2); after, 20.6 s (score 246.8).

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
