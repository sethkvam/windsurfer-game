# 17: Replay the best Windward Circuit lap as a ghost (A17)

Legacy ID: A17
State: open
Status: ready-for-human
Category: enhancement
Finding: Ideas
Original status: Open (after A7)
Migrated: 2026-10-02
Source commit: 0a34a5c8e9aa7cd92a86347b826d868462b3976f
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#feature-ideas)

## What to build

Ghost replays from recorded `RiderIntent` streams

## Blocked by

- [A7: Extract the headless RiderSim](07-headless-rider-sim.md) — closed at migration.

## Acceptance criteria

- [x] Record RiderIntent streams and the weather seed for the best Windward Circuit lap.
      (Done with sampled poses rather than intents; see the 2026-10-03 comment.)
- [x] Replay the recorded lap as a ghost.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

### 2026-10-03 — implementation (Claude)

The ghost records sampled poses, not `RiderIntent` streams. Re-simulating
intents would need a full `RiderSim` snapshot at gate 1 (the lap starts at
speed, not from spawn), plus the wind field's weather-transition state, the
sea state and the collision world. Any later physics or tuning change would
also make every saved ghost drift off the course. Recorded poses stay valid
across physics changes and need no weather seed. The deterministic regression
fixture the prioritization notes mention is not part of this; build it
separately on the rider sim if it is wanted.

- `GhostLap` (`godot/gameplay/ghost_lap.gd`) records poses at 15 Hz on the
  course clock: the visual rig in world space plus the sail and rider rigs.
  It interpolates between samples, caps laps at 300 s, and validates files on
  load (`store_var` with no object decoding, about 1.3 KB per second of lap).
- `GhostDirector` (`godot/gameplay/ghost_director.gd`) follows
  `CourseDirector`'s lap state. It records every lap and keeps it only when
  the lap sets a new personal best, saving it to
  `user://ghosts/windward-circuit.ghost`. During the next lap it replays the
  ghost as a translucent, shadowless copy of the hero model on the same clock,
  fading it out within 3–9 m of the player so it never fills the view. A ghost
  is played only while its time matches the profile's course best, so a
  profile reset retires it. Headless runs never save.
- Existing personal bests have no ghost until they are beaten.

Verified headless: the new `ghost_replay_test` passes, as do
integration_smoke, presentation, course_director, graphics_fx and the
main-scene smoke. A rendered `capture_visual.gd … ghost` frame shows the
translucent ghost beside the live rider. Still to check by hand: how it reads
in a real lap (visibility on bright water, fade distance, distraction). That
is section 5 of
[playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).
