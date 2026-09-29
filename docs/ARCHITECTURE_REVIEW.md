# Architecture review — 2026-09

A snapshot review of the Godot runtime at `0d8239c` (rig-body contact physics).
Findings are ranked; each ends in numbered actions tracked in the
[action list](#action-list). Line references are to that commit and will drift.

## Summary

The sailing simulation is deterministic, module boundaries are enforced by
tests, and the docs rest on playtest evidence. The largest weakness is that
multiplayer riders run a different, much simpler physics model than solo play.
Most other findings trace back to one missing seam: the player controller read
the keyboard/controller directly instead of receiving its input as data.

## What is working

- **Pure, deterministic physics.** `WindField` and `WaveSurface` are functions
  of position and time. The ocean shader uses the same wave numbers as the
  physics. `SailingDynamics.step()` works on reusable typed input/output objects
  and allocates nothing per tick.
- **Clear ownership.** `main.gd` composes the runtime in one place and
  `godot/docs/IMPLEMENTATION_CONTRACT.md` documents who owns what. Gale Run,
  Storm Crown and Warboard rules are self-contained objects that take time as an
  input.
- **Tests pass**, except those that write to hard-coded `/tmp` paths (blocked in
  sandboxed runs).
- **Fallbacks everywhere.** Every Blender model has a procedural stand-in and
  texture/art packs fall back tier by tier.

## Findings

### F1. Multiplayer runs a different physics model

- The host moves every non-host rider with an arcade model
  (`gameplay/native_game_server.gd` `_simulate_player`): fixed turn rate, the
  sail stick sets a target speed up to 44 m/s, flat water, no wind or waves.
- The host's own rider uses the full sail simulation
  (`network/network_gameplay_bridge.gd` `set_authority_transform`).
- Clients predict with the full model, then lerp 18 % toward the arcade
  position on every snapshot (`network_gameplay_bridge.gd` ~L374), which causes
  constant rubber-banding.
- Gale Run is therefore unfair: the host sails with real physics and everyone
  else does not. Bots can sail straight upwind at full speed.
- Found during follow-up: `LocalInputSource` samples at 30 Hz but only on the
  physics ticks where its accumulator fires, so `is_action_just_pressed("jump")`
  and `interact` are dropped on roughly half of all presses. The host also keeps
  only the latest buffered command, so a one-tick `jump` can be overwritten
  before it is simulated.
- Found during follow-up: the network contract's `sail` axis is
  `get_axis("sail_out", "sail_in")` (positive = pull in, used as throttle), the
  opposite sign of the rider's sail axis (positive = push away).

`SailingDynamics` is already pure, so the fix is to run the full rider sim on
the host for every rider. Because wind and waves are analytic, syncing the
weather snapshot and the simulation clock gives every client the same rolling
sea, which also lifts the flat-water limit on multiplayer.

### F2. `WindSurfer` reads `Input` directly

`WindSurfer` polled the keyboard/controller in about ten places, and test
replays had to fake key presses with `Input.action_press`. The 818-line file
mixes input, maneuvers, recovery, grinding, landing scoring and telemetry.
Extract:

- a `RiderIntent` record (steer, sail, jump, boost, grabs, signature, reset)
  filled once per tick;
- a headless `RiderSim` that owns the rider state machine without depending on
  the node tree.

The player, server, bots and replays then share one code path. This unlocks F1
and the ghost/bot features below.

**A6 (done).** `godot/player/rider_intent.gd` holds one tick of control.
`WindSurfer._physics_process` samples local input into `intent` (unless
`reads_local_input` is false), advances the rider with it, then clears the
one-shot presses. `WindSurfer` no longer calls `Input` anywhere.
`tests/rider_intent_test.gd` checks the binding sign conventions and edge
handling. It also checks that a ride driven by filling `intent` directly, with
contradictory keys held down, exactly matches the same script driven through
`Input`. The rider input trials and playtest scripts still press real actions
on purpose, because they test the bindings end to end.

Testing note: when a test calls `Input.action_press` inside a physics tick, the
press reports as `just_pressed` on the next tick. Replays that use `Input` are
therefore one tick late on one-shot presses; replays that fill `RiderIntent`
directly are not.

**A7 (done).** `godot/player/rider_sim.gd` now owns the rider state machine:
sail trim, maneuvers, sailing forces, vertical motion, jumps and landing
scores, grinding, wipeout and recovery, and reset. `RiderSim.step(delta,
intent)` needs no `Input`, scene tree or autoloads:

- It moves a duck-typed body (`global_transform`, `velocity`,
  `move_and_slide()`). `WindSurfer` passes itself, so world collisions still
  apply. Headless owners use `RiderSim.FreeBody`, which just integrates
  position.
- Gameplay events leave through the `event_emitted` signal. `WindSurfer`
  forwards them to `GameEvents`.
- An optional presenter handles presentation, VFX, telemetry, trick poses and
  grind snaps. `WindSurfer` is the presenter; headless riders have none.
- Grind rails come from an optional `rail_source` callable, and tuning from a
  `tuning` dictionary that the owner sets.

`WindSurfer` (now ~290 lines, down from ~830) is the scene-tree adapter. It
still exposes `heel_angle`, `is_wiped_out`, `trick_controller` and similar
properties, which now forward to `sim`, so the camera, VFX, network bridge and
HUD are unchanged. Tests that reached into private internals now go through
`surfer.sim`.

How behavior was checked: a 1,500-tick scripted ride (sailing, tack start,
jump, trick landing, wipeout, all recovery phases) produced a bit-identical
transform/velocity/trim trace and event log before and after the extraction.
The six-case rig input replay report is also identical to the pre-refactor
run. `tests/rider_sim_test.gd` runs the sim with no scene tree: an unparented
`WindField`, a `FreeBody` and scripted intents. It covers a beam reach
(7.4 m/s), a jump and landing, determinism, the no-go limit (a head-to-wind
rider drifts backward at 1.14 m/s rather than sailing upwind), wipeout recovery
through every phase, and reset.

### F7. Rig-body contact depends on the presentation rig

Found during A7. The swept body/rig collision (`RigBodyContact.resolve`) runs
inside `RiderPresentation.advance`, against the authored rider pose, foot
support and hand rails. Its results feed back into physics: the accepted sail
rotation, a roll moment, and rig-contact falls. So a rider with no presentation
(`RiderSim` without a presenter, as a host would run remote riders or bots)
keeps its requested sail rotation and never gets a rig-contact fall, while a
locally presented rider does. For A10, either give host-side riders a
lightweight contact model that doesn't need the authored rig, or accept and
document the difference. Otherwise client prediction and host authority can
diverge during tacks and gybes.

### F3. `GameHUD` is too large

At 1,171 lines it holds settings, Rider Lab, the tutorial card, the course
panel, tricks, the compass, toasts and telemetry. Splitting it into one panel
per concern, each fed by the same telemetry snapshot, would make HUD changes
much cheaper.

### F4. Avoidable per-tick work

- The player builds a ~45-key telemetry dictionary 60 times a second.
- `GameEvents` remaps legacy key names and deep-copies the result twice
  (`core/game_events.gd` ~L81).
- `get_nodes_in_group("grind_rail")` runs on every airborne tick.
- The sailing-tuning dictionary is rebuilt every tick.

### F5. Test and tooling gaps

- About ten tests hard-code `/tmp` paths; `player_profile_test` fails only for
  that reason under a sandbox.
- `wave_contact_test`, `water_overhaul_test`, `wave_runtime_test`,
  `world_structure_test` and `first_person_test` print no `PASS` line.
- `validate.sh` launches Godot ~55 times in sequence; one runner process with a
  shared base test class would be much faster.
- No CI (no `.github/`).
- `go.sh` hard-codes the Godot_mono path; `validate.sh` already discovers Godot.

### F6. Repository size

`docs/playtests` holds ~805 committed PNG/MP4 files (~330 MB) and the pack is
~347 MB. Every clone pays for it.

## Feature ideas

`TASKS.md` gates new modes and networking on the current milestone, which only
waits on three human playtests. Running those sessions is the most valuable
next step. After that:

1. **Ghost replays** of your best Windward Circuit lap: recorded `RiderIntent`
   stream plus weather seed, a few KB each.
2. **Real-physics bots** that must tack upwind, driving the same sim.
3. **Visible gusts** darkening the water where `WindField`'s gust band travels.
4. **Sail size choice** (fixed 6.2 m² today, `core/game_config.gd`).
5. **Daily seeded conditions** with a local best per seed.
6. **Courses as data** instead of code in `world_builder.gd`.
7. **Polish:** controller rumble on gusts/landings/catapults; photo mode.

## Action list

Suggested order: A1 → A2–A5 → A6–A7 → A20 → A8–A11 → rest.

| ID | Finding | Action | Status |
| --- | --- | --- | --- |
| A1 | Milestone | Run the three uncoached playtests in `godot/docs/FIRST_SESSION_PLAYTEST.md` | Open (human) |
| A2 | F5 | Replace hard-coded `/tmp` test paths with `OS.get_environment("TMPDIR")` / `user://` | Open |
| A3 | F5 | Add `PASS` lines to the five silent tests | Open |
| A4 | F5 | Add a headless Godot GitHub Actions job running `validate.sh` | Open |
| A5 | F5 | Make `go.sh` reuse `validate.sh`'s Godot discovery | Open |
| A6 | F2 | Add `RiderIntent`; `WindSurfer` consumes one intent per tick and no longer reads `Input` | Done |
| A7 | F2 | Extract a headless `RiderSim` (maneuver, recovery, trim, landing, grind state) from `WindSurfer` | Done |
| A8 | F1 | Fix `LocalInputSource` edge loss: latch `jump`/`interact` between 30 Hz samples; host keeps edges until simulated | Open |
| A9 | F1 | Align network `sail` sign with `RiderIntent.sail` and carry grabs/signature | Open |
| A10 | F1 | Run `RiderSim` on the host for every rider (and bots); remove the arcade model | Open (after A20 decision) |
| A11 | F1 | Sync weather snapshot + simulation clock; drop the multiplayer flat-water lock | Open (after A10) |
| A12 | F4 | Cache the grind-rail list; cache sailing tuning until settings change | Open |
| A13 | F4 | Drop the second telemetry deep copy; publish HUD telemetry at 20–30 Hz | Open |
| A14 | F3 | Split `GameHUD` into per-concern panels fed by one telemetry snapshot | Open |
| A15 | F5 | Single-process test runner with a shared base test class | Open |
| A16 | F6 | Move playtest evidence to Git LFS or release attachments; keep representative frames | Open (needs decision) |
| A17 | Ideas | Ghost replays from recorded `RiderIntent` streams | Open (after A7) |
| A18 | Ideas | Real-physics bots | Open (after A10) |
| A19 | Ideas | Visible gusts, sail size, daily seeds, courses as data, rumble, photo mode | Backlog |
| A20 | F7 | Decide how presenter-less riders model rig-body contact (lightweight solver vs. documented difference) | Open (needs decision) |
