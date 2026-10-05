# 19: Scope later sailing and presentation features (A19)

Legacy ID: A19
State: open
Status: ready-for-agent
Category: enhancement
Finding: Ideas
Original status: Backlog
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Visible gusts, sail size, daily seeds, courses as data, rumble, photo mode

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

This remains the original grouped backlog item. Scope individual ideas during triage: visible gusts, sail size choice, daily seeded conditions, courses as data, controller rumble, and photo mode. The review's Feature ideas section provides the original descriptions.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-03: Visible gusts are built on `t3code/visible-gusts`. `WindField.apply_gusts_to` publishes the gust band's phase, direction, wavelength and strength to the ocean shader every physics tick. The shader darkens the water, roughens ripples and cuts sky reflection with the same envelope riders feel. Noise wobbles the band edges and breaks the band into cat's-paw patches; it never shades water outside the band. `weather_wind_field_test` checks that the shaded envelope matches `sample_at`; `capture_visual.gd … gusts` renders a downwind chase-height view for visual comparison. Sail size, daily seeds, courses as data, rumble and photo mode remain open.

2026-10-05 — Decision (owner): build all four remaining ideas: courses as data, daily seeded conditions, sail size choice and photo mode. Rumble shipped with game-feel 01 and visible gusts shipped earlier, so both are done. Order: courses as data, then daily seeds, then sail size, then photo mode.

2026-10-05: Courses as data is done. `CourseDefinition` (`godot/gameplay/course_definition.gd`, a typed `Resource`) holds a course's id, ordered gate positions, gate yaw in degrees, gate trigger half-extents and route buoy positions. The Windward Circuit is `godot/gameplay/courses/windward_circuit.tres`. A probe generated it from the old `WorldBuilder` formula: positions are bit-identical and headings differ by at most 1.3e-7. `WorldBuilder.course` places the gate art and buoys from it. `CourseDirector.configure(player, course)` reads gates, order and trigger size straight from the definition and no longer searches the scene tree for `course_gate` nodes. Its `course_id` keys the profile best in `ProfileDirector` and the ghost in `GhostDirector`, whose path comes from `GhostDirector.save_path_for(id)`. The id is still `windward-circuit`, so existing personal bests and `user://ghosts/windward-circuit.ghost` remain valid. Gale Run's live route was already built from the course gates through `get_checkpoint_route()`, so it now comes from the same data with unchanged ids, positions and radius. `GaleRunAuthority.DEFAULT_ROUTE` is a separate fallback that is only used when a server is built without a route. It was left in code. Ramps, grind rails and the spawn point also stay in code because they belong to the arena, which Freeride uses as well. The HUD course titles are still literals; the HUD split is a separate piece of work.

Verified (Godot 4.7.2, run individually): `course_director_test` (Windward data matches the pre-data gate layout; a test-only second definition, `tests/fixtures/straight_test_course.tres`, drives the full timing suite, and its 90° last gate fails the run if the yaw is ignored), `world_structure_test` (gate nodes sit at the definition's transforms), `ghost_replay_test`, `grind_rail_course_test`, `activity_controller_test`, `activity_director_test`, `activity_hud_test`, `integration_smoke_test`, `profile_director_test`, `native_game_server_test` and a 30-frame main-scene smoke all pass. The parallel batch finished in 14–25 s wall time. Daily seeded conditions, sail size choice and photo mode remain open.

2026-10-05: Daily seeded conditions are done as the **Daily Circuit**. It is the Windward Circuit sailed in the day's conditions, and everyone gets the same conditions on a given UTC date. Riders start it from the Windward Circuit card's "Daily · YYYY-MM-DD" button. `gameplay/daily_circuit.gd` turns the date into a weather seed (`YYYYMMDD`), a weather start time and a sea. The start time is the start of the provider's clear, overcast or after-squall rain phase, so a lap never runs into the squall. The sea is Flat Water, Gentle Chop or Rolling Swell. Big Wave Sets is excluded because it changes the course too much to compare times. The conditions are applied while the countdown holds the world paused:
- `WeatherDirector.start_fixed_weather` runs a second seeded `SimulatedWeatherProvider` and pauses the player's own provider where it is.
- `WindField.start_fixed_conditions` restarts the wind clock with the weather, swell direction and sea already in place, with no transition, and holds the sea through `sea_override`. It does not change `GameSettings`, so the player's saved sea setting is never touched.

Leaving the activity stops both. The weather resumes exactly where the player's provider paused, and the sea returns to the player's setting. `CourseDirector.set_record_id` keys the run to `windward-circuit@YYYY-MM-DD`:
- `ProfileDirector` supplies that day's best.
- `GhostDirector` loads and saves that day's ghost beside the course ghost and deletes older daily ghost files.
- `PlayerProfile` keeps the 7 most recent daily bests in `course_best_seconds` and leaves the Windward best separate.

The progress overlay leaves out daily keys. Activity selection shows "Today's best" on the Windward card, and the daily results show today's best.

Verified (Godot 4.7.2, suite runner, 11 tests in 4.8 s): `daily_circuit_test` (1.2 s):
- UTC date turnover and the seed → conditions mapping.
- A month of dates uses all three seas and never Big Wave Sets.
- Two runs of the same date produce identical wind velocity and water height, sampled every 2 s for 120 s at three course points, with 15 s of the player's own weather sailed between them. Another date samples different wind.
- Daily bests are pruned to 7 days, and the Windward best is untouched.
- In the main scene, the Daily button starts the daily under today's record and sea, a lap stores the daily best apart from the Windward best, and leaving restores the record, best, sea and the exact paused weather snapshot.

`ghost_replay_test` now also checks per-day ghosts and that only today's daily ghost file is kept. The activity, profile, course, weather, integration-smoke and native-server tests still pass. Sail size choice and photo mode remain open.
