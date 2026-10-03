# Windfall handoff: rider intent and headless RiderSim

Sep 29, 2026 · @Seth

> Snapshot of the living handoff doc (https://claude.ai/code/artifact/cc0d4ef9-24de-4ceb-be0a-d29dd4d90e8c), exported 2026-09-29. Edit the doc, then re-export to refresh this copy.

> Tracker migration, 2026-10-02: current A1–A26 issue state lives in the
> [Local Markdown tracker](../.scratch/architecture-review/README.md).
> The exported snapshot below retains its older statuses and decisions;
> use the individual issue files and `TASKS.md` for current work.
> The test-writing gotchas below are maintained in
> [Writing rider tests](../godot/README.md#writing-rider-tests).

## State of play

Every rider now runs one headless state machine (`RiderSim`) with one headless body model (`RiderStance`), driven by one control record per tick (`RiderIntent`). A displayed rider and a headless rider now sail identically. Multiplayer still runs a separate arcade model; A10 is unblocked. A6, A7 and A20 are all committed on `main`, and the working tree is clean.

| Action | What | State |
| --- | --- | --- |
| A6 | `RiderIntent`: all rider control arrives as one record per physics tick; `WindSurfer` no longer reads `Input` | Committed as `0d76af8` |
| A7 | `RiderSim`: rider state machine extracted from `WindSurfer` into a class that needs no scene tree | Committed as `aa3d642` |
| A20 | `RiderStance`: the rider's body on the board (torso, steps, grips, hand transfers, body/rig contact) moved out of the presentation; presentation only displays it | Committed as `6bead68` |
| Review | Findings F1 to F7 and actions A1 to A20 in `docs/ARCHITECTURE_REVIEW.md` | Committed with A20 |

This handoff is also kept in the repo as `docs/HANDOFF.md`, exported from this doc on 2026-09-29.

## How the rider is structured

Every rider, local or not, runs through the same `RiderSim.step(delta, intent)`; `WindSurfer` is now only the scene-tree adapter around it.

```mermaid
flowchart TD
    local["Local player<br/>Input sampled once per tick"] --> intent
    bots["Bots and replays<br/>Fill the intent directly"] --> intent
    host["Network host (A10)<br/>Planned: one sim per rider"] -.-> intent
    intent["RiderIntent<br/>Steer and sail axes; held boost and grabs<br/>One-shot jump, signature and reset"] --> sim
    sim["RiderSim.step(delta, intent)<br/>Trim, tacks and gybes, sailing forces<br/>Jumps, landings, grinding, wipeout, reset<br/>RiderStance: torso, grips, rig contact"]
    sim --> body["body<br/>WindSurfer, with collisions<br/>or FreeBody when headless"]
    sim --> presenter["presenter (optional)<br/>WindSurfer: shows the stance<br/>VFX, camera cues, telemetry"]
    sim --> events["event_emitted<br/>Forwarded to GameEvents<br/>by WindSurfer"]
```

In game WindSurfer supplies all three; the network host gives each remote rider and bot a collision `CharacterBody3D`, and a standalone room (tests) uses a FreeBody.

`WindSurfer` still exposes `heel_angle`, `is_wiped_out`, `trick_controller` and its other long-standing properties, forwarded to `sim`, so the camera, VFX, network bridge and HUD did not change. Since A20 the body model, including rig-body contact, runs in RiderStance for every rider, displayed or not.

## Verification

The extraction changed no behavior: a recorded ride and the rig input replay match the pre-refactor run exactly, and the full suite passes except five known `/tmp` failures.

| Check | Result |
| --- | --- |
| 1,500-tick scripted ride (sailing, tack start, jump, trick landing, wipeout, all recovery phases) | Transform, velocity, trim and event log bit-identical before and after |
| Rig input replay, six rolling-swell cases | JSON report identical to baseline (ignoring runtime), no invariant errors |
| `rider_sim_test.gd`, no scene tree | Pass: beam reach 7.4 m/s, head-to-wind drifts back 1.14 m/s, deterministic, recovery through every phase, reset |
| `rider_intent_test.gd` | Pass: intent-driven ride matches the `Input`-driven ride exactly |
| Full `validate.sh` list | Pass except `player_profile_test`, `input_bindings_test`, `playtest_session_test`, `weather_condition_test`, `first_person_test` (all write to hard-coded `/tmp`, blocked by the sandbox) |
| Playtest scripts outside the suite | All parse (`--check-only`) |
| Main-scene runtime smoke | Pass |

To rerun: `GODOT_BIN=/Applications/Godot_mono.app/Contents/MacOS/Godot bash godot/scripts/validate.sh`. It stops at the first failing test, so under a sandbox it halts at `player_profile_test`. Run the remaining tests one by one until A2 lands. `first_person_test` hangs rather than fails when `/tmp` is blocked, so give it a timeout.

A20 checks (2026-09-29):

| Check | Result |
| --- | --- |
| Presented vs headless rider, 14 scenarios at 8 and 13 m/s | Zero position gap, zero sail-angle gap, identical events (was up to 26 m apart) |
| Per-tick stance trace against the pre-port build, 1,500 ticks | Stages, foot support, grips and rails identical every tick; numbers within about 1e-4 (0.02 worst, after a forced wipeout) |
| Rig input replay against the pre-port build | Invariants hold; metrics moved under 1 mm and 0.002 degrees of heel |
| `rider_stance_test.gd` | Pass: skeleton table matches the GLB; 13 m/s tack with 199 contact-blocked ticks shows zero divergence |
| Step cost, tight loop | Headless 0.26 ms (was 0.047), displayed 0.38 ms (was 0.34) |

## Open decisions

A20 was decided (option A) and is done; A16 and A1 remain with the owner.

| ID | Decision | Options | Blocks |
| --- | --- | --- | --- |
| A20 | How riders with no presentation model rig-body contact | Write a lightweight contact check as a headless stance model (option A, done 2026-09-29); the presentation only displays it | A10 (host runs `RiderSim` for every rider) |
| A16 | Repo size: about 805 playtest PNG/MP4 files, about 330 MB | Git LFS, or release attachments plus a few representative frames | Nothing directly; every clone pays until then |
| A1 | Run three uncoached new-player playtests on the revised controls | Human task, per `godot/docs/FIRST_SESSION_PLAYTEST.md` | The current milestone, and by `TASKS.md` all networking work (A8 to A11) |

Why A20 matters, measured: identical inputs through a presented and a headless rider (14 runs, 8 and 13 m/s) diverge in three ways. The visual sail smoothing alone drifts a plain reach 0.7 to 1.7 m in 15 s. The tack/gybe route hold (sail kept on the entry side until the animated rider walks around the mast) puts the sails up to 100 to 130 degrees apart and the riders over 1 m apart within 1 to 2.5 s. Collision blocked the rig in about 55% of ticks in 13 m/s tacks, with roll moments up to about 470 Nm. Event sequences differed in 4 of 14 runs.

| Option | Summary | Tradeoff |
| --- | --- | --- |
| A (chosen) | Headless stance model; presentation only displays it | Right long-term; high effort; handling changes, needs retuning and playtests |
| B | Accept and document the gap | No work; maneuver rubber-banding; ghosts drift |
| C | Presentation purely visual everywhere | Little code; removes tuned behavior |
| D | Host runs the full presented rider per rider | No behavior change; about 0.34 ms vs 0.047 ms per rider tick; physics stays tied to the animation rig |

Result: the port turned out faithful, so option A kept today's handling rather than changing it. No new playtest evidence is needed for A20.

## Next steps

Clear the test-tooling debt next so the suite runs clean; A10 is unblocked but still waits on the playtest milestone. The full table is in `docs/ARCHITECTURE_REVIEW.md`.

- [x] Review and commit A7 (`aa3d642`)
- [x] A20: move the rider's body model into headless `RiderStance`
- [x] Review and commit A20 (6bead68)
- [ ] A2: replace hard-coded `/tmp` test paths with `TMPDIR` or `user://` (5 failing tests, about 10 files)
- [ ] A3: add `PASS` lines to `wave_contact_test`, `water_overhaul_test`, `wave_runtime_test`, `world_structure_test`, `first_person_test`
- [ ] A4: add a headless Godot GitHub Actions job running `validate.sh`
- [ ] A5: make `go.sh` reuse `validate.sh`'s Godot discovery
- [ ] A8: latch `jump`/`interact` in `LocalInputSource` between 30 Hz samples; host keeps one-shot presses until simulated (after the milestone)
- [ ] A9: align the network `sail` sign with `RiderIntent.sail`; carry grabs and signature (after the milestone)
- [ ] A10: run `RiderSim` with a `FreeBody` on the host for every rider and bot; delete the arcade model in `native_game_server.gd` (unblocked; after the milestone)
- [ ] A11: sync weather snapshot and simulation clock; drop the multiplayer flat-water lock

Independent of that chain: A12/A13 (per-tick waste, now including the stance's hot loops), A14 (split `GameHUD`), A15 (single-process test runner), A17 ghost replays (record `RiderIntent` streams plus weather seed; a headless replay now matches what the player saw).

## Gotchas and pointers

- **Scripted jumps via `Input` land one tick late.** `Input.action_press` inside a physics tick reports `just_pressed` on the next tick. Replays that fill `RiderIntent` directly have no lag; `rider_intent_test` presses one tick early to compare the two.
- **Forwarding properties need setters and real types.** `WindSurfer.contact`, `rig_contact` and `trick_controller` must stay assignable (tests swap them), and must be typed with their scripts, or `:=` inference breaks in callers such as `rider_input_trials.gd`.
- **`RiderSim` reads the body, never caches it.** Tests edit `surfer.global_position` and `surfer.velocity` between calls; the sim sees those edits because `WindSurfer` is the body. Keep it that way rather than copying transform state into the sim.
- **`FreeBody` ignores collisions.** It only integrates position. The game's host passes `NativeGameServer` a `body_factory` so its riders collide; a room built without one lets riders sail through islands.
- **New `class_name` scripts need an import.** Run `Godot --headless --path godot --import` so the class cache and `.uid` files update; `.uid` files are committed for tests and scripts.
- **Behavior baselines.** Before refactoring rider code, record a full-precision ride trace (`var_to_str` of transform, velocity, trim, events) and diff after. That is how A7 was proven identical.

Since A20:

- **Regenerated hero art must update the stance table.** `RiderStance.JOINTS`, `GRIPS`, `SAIL_BASE` and `LIMB_ANCHORS` are copied from `windsurfer_hero.glb`; `rider_stance_test` fails if the asset moves a joint, grip or limb pivot.
- **Presentation has two modes.** Bound (`bind_stance`, used by `WindSurfer`): display only. Standalone (rig tests): it owns and advances its own stance, so `visual.advance(frame, delta)` still solves contact. Tests read contact state through `visual.stance.*`.
- **Advancing a WindSurfer's pose in tests** goes through `surfer.sim._advance_stance(...)` or `surfer.sim.stance.advance(frame, delta)`; `presentation.advance` alone only redraws.
- **Stance cost.** A headless step is 5 to 6 times dearer than before A20 (0.26 ms in a tight loop). The string-keyed joint lookups inside 24 fit iterations and the 1 cm contact sweeps are the first targets if a host gets tight.

Key files: `godot/player/rider_intent.gd`, `godot/player/rider_sim.gd`, `godot/physics/rider_stance.gd`, `godot/player/rider_presentation.gd`, `godot/player/wind_surfer.gd`, `godot/tests/rider_sim_test.gd`, `godot/tests/rider_stance_test.gd`, `godot/tests/rider_intent_test.gd`, `godot/docs/IMPLEMENTATION_CONTRACT.md`, `docs/ARCHITECTURE_REVIEW.md`, `godot/gameplay/native_game_server.gd` (arcade model to replace).
