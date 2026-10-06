# 01: Add the Downwind Slalom and rotate the Daily between courses

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-06
Source: owner request after A19 (courses as data)

## What to build

A second gate course that sails differently from the Windward Circuit, and a
Daily Circuit that rotates between the courses so it is not the same layout
every day.

## Acceptance criteria

- [x] A new course is a `CourseDefinition` resource plus one catalog line.
- [x] The course has its own activity card, start position, HUD title,
      personal best and ghost.
- [x] Only the course being timed shows and collides; Freeride, Gale Run and
      the menu keep the Windward Circuit.
- [x] The Daily Circuit alternates the courses by UTC date, and only today's
      daily ghost is kept, whichever course earlier days used.
- [ ] Feel check in [playtest 01 §7](../../playtests/issues/01-game-feel-and-recovery-session.md).

## Comments

### 2026-10-06 — built (Claude)

**Downwind Slalom** (`godot/gameplay/courses/downwind_slalom.tres`, id
`downwind-slalom`). Seven gates zigzag from the north-west corner to the east
of the arena, about 390 m per lap. Every leg is a broad reach and there is a
gybe after each gate. Riders start 30 m south of gate 1, heading for it on a
broad reach. Each gate faces its incoming leg, so riders cross square-on.
Twelve low buoys mark the legs.

Layout checks, for the weather's whole wind range (from 295° to 336°):

- Leg angles to the true wind are 96–156°, so no leg is upwind or dead
  downwind.
- Gates clear the islands by at least 19 m, rails by 19 m and ramps by 82 m.
  Every leg clears the islands by at least 15 m.

A host bot, racing the gates as a Gale Run route, cleared gates 1–7 in 57 s
with no wipeouts, at 12–19 m/s between gates.

**Code.**
- `CourseDefinition` gained `title` and an optional `spawn` (x, y, z, yaw, as
  Skill trials use).
- `gameplay/courses/course_catalog.gd` lists every course.
- `WorldBuilder` builds every catalog course under its own root, such as
  `DownwindSlalomCourse`, and batches its art under the course id.
  `set_active_course` shows one course and hides the others. Hidden roots are
  disabled, so their gate pillars leave the physics space.
- `CourseDirector.set_course` re-times laps on another course. It emits
  `course_changed`, which `main.gd` connects to the world, and
  `record_changed`, which keeps the best and the ghost per course.
- `ActivityDirector` picks the course from the activity id, where a course's id
  is its activity id, or from today's Daily. It moves the spawn to the course's
  start. Selection and every other activity go back to the Windward Circuit
  and the home spawn.

**Daily rotation.** `DailyCircuit.course(date)` takes the catalog's courses in
turn by UTC day number. The record id is `<course>@<date>`, so 2026-10-05
was `downwind-slalom@…` and 2026-10-06 is `windward-circuit@…`. The Windward
card's button reads "Daily · <course title>". The conditions per date are
unchanged.

**Verification** (Godot 4.7.2):
- `world_structure_test`: both courses' gates sit at their definitions, and
  only the active course is visible and processing, including its batched
  art. Swapping courses swaps them. 74 batched props in 67 draw batches.
- `activity_director_test`: starting the slalom times and shows its gates,
  holds the rider at its start under its own title and record, and leaving
  restores the Windward Circuit and the home spawn.
- `daily_circuit_test`: courses alternate by date, and the Daily times and
  shows today's course.
- `ghost_replay_test`: an older daily ghost from the other course is removed.
- A windowed capture shows the slalom start and an overview with only the
  slalom's gates.
- The main-scene smoke run is clean.
- Full suite: all 66 tests pass. That includes `ghost_replay_test`, which was
  rerun after a typing fix. `big_wave_runtime_test` sails near slalom gate 2
  with the Windward Circuit active and hits no gate colliders.
