# 03: Add short skill challenges

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-03
Source: [Claude's build prioritization thoughts](../../build-prioritization/claude-build-prioritization-thoughts.md#new-ideas)

## What to build

Bite-sized objectives that give players goals after the tutorial, for example
"carve-gybe without dropping off the plane" or "clear 3 gates in a gust."

## Context

These build on systems that already exist or are planned: the course director
and gates, planing state (01), ghost replays (A17), daily seeded conditions and
visible gusts (A19). A fixed seed per challenge makes results comparable, and a
ghost of the best attempt gives something to beat.

## Scope to resolve

- How challenges are defined (data vs. code) and how many to start with.
- Where they are offered: activity selection, a challenge list, or both.
- What the profile stores per challenge (best time, pass/fail, ghost).

## Acceptance criteria

- [x] Ship a small first set of challenges, each with a clear pass condition
      evaluated from gameplay telemetry.
- [x] Retain each challenge's best result in the player profile.
- [x] Reach challenges from the existing activity-selection flow.

## Comments

2026-10-05 — Triage: build after courses as data and daily seeds (A19). Start with three code-defined challenges reached from activity selection, storing the best result per challenge in the profile.

2026-10-05 — Built as **Skill trials**. The lead chose the name so these are not confused with the profile's long-term "challenges"; `CONTEXT.md` now defines both Skill trial and Daily Circuit.

- **Definition:** one small table, `SkillTrialDirector.TRIALS` in `godot/gameplay/skill_trial_director.gd`. Each trial sets:
  - a weather seed and weather start time, plus the weather fields pinned over that seed;
  - a sea;
  - a start position and heading, and an optional launch speed;
  - a time limit and a score: exit speed, where higher is better, or seconds, where lower is better.
- **Fixed conditions:** trials reuse the Daily Circuit seam: `WeatherDirector.start_fixed_weather` and `WindField.start_fixed_conditions`. Leaving a trial restores the player's start, weather and sea.
- **The three trials:**
  1. *Carve gybe on the plane*: 10 m/s from the east with 0.5 m/s gusts, Gentle Chop. You start at 9 m/s on a port broad reach in open water between the start and the South Islet. You pass by completing a gybe with no `planing_changed(false)` between `maneuver_started("gybe")` and `maneuver_completed("gybe")`. You fail if the gybe starts off the plane, you drop off mid-gybe, you wipe out, or 25 s run out. The result is the exit speed.
  2. *Gust gates*: 11 m/s from the north with +7 m/s gusts every 7 s, the after-squall rain weather and Gentle Chop, from the normal spawn. You pass on `gate_cleared` for gate 3 within 60 s. The result is the time. The course runs under its own record, so no Windward best or ghost appears.
  3. *Pump onto the plane*: 7 m/s steady wind, Flat Water, the same reach as trial 1, starting at rest. You pass on `planing_changed(true)` within 15 s. The result is the time to plane.
- **Where:** the activity menu has a "Skill trials" section with Start buttons and "Best …" / "Not passed yet" lines. They use the normal countdown, play and results flow. Results say "passed" or "not passed" with the best, and **Retry** is the rematch. R (board reset) restarts an attempt.
- **HUD:** a new `ui/hud/skill_trial_panel.gd` HudPanel shows the objective, live status (e.g. "GYBING ON THE PLANE", "GATES 2 / 3"), the clock against the limit and the best. It is fed by a new `GameEvents.skill_trial_updated` signal.
- **Profile:** `records.skill_trial_bests` stores the best passing score per trial. Older profiles load with an empty table.

Tuning (main scene, scripted `RiderIntent`s, measured with a probe):
- Carve gybe in 10 m/s from 9 m/s: steering 1.0 or 0.6 after 1 s or 3 s passes with an exit of 13.1–14.6 kn. Steering 0.35 drops off the plane mid-gybe, and 0.2 never starts a gybe. In 9 m/s even 0.6 dropped off; in 11–12 m/s 0.35 often held the plane.
- Pump in 7 m/s from rest: strokes every 0.6, 0.8 and 1.0 s plane at 5.7, 7.6 and 10.3 s. No pumping and spamming every 0.1 s never plane.
- Gust gates: a steer-at-the-gate autopilot clears 3 gates in 34–45 s, and no steering times out.

The first lane I tried headed both trials into the North Islet, so they now start at (30, −30) heading 150°. Probe caveats:
- A starboard-tack spawn starts with the sail on the wrong side, because `reset_to_spawn` always sets the sail to +0.66 rad. Port tack is used for now.
- `NetworkGameplayBridge.go_offline()` re-enables the rider's physics, so a test that steps the rider by hand must disable it again after each exit.

Verified (Godot 4.7.2): `skill_trial_test` (3.9 s in the suite runner) runs every trial through activity selection in the main scene with scripted intents:
- A committed carve passes and a slow carve fails with "Dropped off the plane".
- 0.8 s pumping passes, and waiting or spamming fails.
- The gate autopilot passes.
- Each trial's best reaches the profile and the selection note.
- R restarts the clock and launch.
- Retry re-enters the trial's conditions.
- Exit restores the player's spawn, the paused weather snapshot and the sea setting.
- An older profile loads with no trial bests, and the best only improves.

The full suite passes (64 tests in 40.4 s). The rig input replay (`rider_input_trials.gd rig-contact-validation --subset --sea=2`) runs 6 cases with no invariant errors in 1.7 s, and a 30-frame main-scene smoke run is clean. Windowed captures show activity selection with the Daily button and the Skill trials list, and the carve-gybe trial mid-gybe with its card showing "GYBING ON THE PLANE".

What a human needs to check (section 8 of [playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md)):
- Is the carve-gybe window (firm carve holds the plane, slow carve drops it) fair and readable?
- Are the 60 s and 15 s limits tight but fair for a competent rider on a first try?
- Is the trial card readable without hiding anything?

The tuning assumes Balanced sailing realism and the default sail. The sail-size setting being built in parallel may shift these numbers.
