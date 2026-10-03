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
- **Tests pass**, including in sandboxed runs: scratch files go under `$TMPDIR`
  (A2).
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

**A10 (done, 2026-10-02).** `NativeGameServer` now keeps one headless
`RiderSim` for every rider it does not get from the host's own `WindSurfer`:
remote peers and bots. Each physics tick it fills a
`RiderIntent` from the rider's latest input command
(`NetworkContract.fill_rider_intent`), steps the sim in the game's own
`WindField`, and writes position, yaw and velocity back into the room state.
The arcade model and its constants are gone.

- **Same handling as the client.** Input commands carry the player's sailing
  `realism` level (protocol 3), and the host sims that rider with the matching
  tuning (`RiderSim.tuning_for_realism`, now also the source for
  `GameSettings`). In `native_game_server_test`, 10 s of identical intents
  through the room and through a bare `RiderSim` on the same wind end 0.0000 m
  apart.
- **Room rules still apply.** A combat respawn or reset that moves a rider in
  the room state restarts its sim at the new pose; a knockback changes only
  its velocity. Riders hold still during countdown, results and active
  Warboard play, exactly when a client freezes its predicted rider. A tailwind
  pickup keeps boost full, for remote riders on the host and for the local
  rider through its snapshot.
- **Bots sail the same physics.** The Squall bot steers toward its circling
  target, beats close-hauled (75° off the wind) and tacks when the target is
  20° onto the other side, using Accessible assists for trim and balance. A
  bot that makes no headway for 6 s restarts where it is on a beam reach.
  Over a 5-minute probe it averaged 10 m/s, with 12 tacks/gybes, 8 wipeouts
  and 5 restarts. Better bots remain A18.
- **World collisions.** In game the bridge gives each host-side sim a
  `CharacterBody3D` with the local rider's board collider (layer 0, mask 1),
  so remote riders and bots stop at islands and meet ramps as the client's
  predicted rider does, and never block each other. A standalone room (tests)
  falls back to a collision-free `FreeBody`. Grind rails come from the scene.
- **Known gap.** Host and clients still sample wind at their own clocks and
  multiplayer is still flat water, so the client's 18 % snapshot correction
  stays until A11.
- **Found during A10 (A24).** A wipeout that starts mid-tack can recover into
  a rig-contact deadlock: the route around the mast restarts (stage 1) with
  the rider on the wrong side of the mast. The body cannot pass the rig and
  the rig cannot swing past the body, so the sail stays near 0° and the board
  drifts backward until reset. Seen in the bot probe at t≈60 s (body x=+0.27,
  route target x=−0.6, sail held at −1° for 60 s). It is in the shared
  `RiderStance`, so players can hit it too.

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
  (Since A20 the rider's body model lives in `RiderStance`, which runs with or
  without a presenter.)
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

**Measured (2026-09-29).** Identical open-loop intents drove a presented
`WindSurfer` and a headless `RiderSim` through the same wind. There were 14
runs: reach, carve up, bear away and slalom scripts at 8 and 13 m/s, 15 s each.
The presentation feeds three things back into physics, not one:

1. **Sail smoothing, every tick.** The visual sail pivot eases toward the
   requested angle at 10/s, and physics reads back that eased angle. On a plain
   reach with no contact at all, the riders drift 0.7–1.7 m apart in 15 s, and
   the sail differs by 3–4° on average.
2. **Tack/gybe route hold.** In route stages 1–2 the rig stays on the entry side
   until the animated rider has walked around the mast (foot steps and hand
   transfers). A headless rig swings at once. Sail angle differs by up to
   100–130°, and the riders are more than 1 m apart within 1–2.5 s of a turn.
3. **Collision.** In 13 m/s tacks the rig was blocked by the body in about 55%
   of ticks (up to 2.9° per tick), giving roll moments up to about 470 Nm. One
   rig-contact fall occurred in 14 runs.

Event sequences differed in 4 of 14 runs (an extra tack and wipeout, or a
wipeout on one side only). A presented rider step costs about 0.34 ms per tick
(including telemetry), against 0.047 ms headless (7×). The presentation
advances rig state only inside the physics step, with no `_process` or
randomness, so it is deterministic.

Options considered:

| Option | Summary | Tradeoff |
| --- | --- | --- |
| A | Move the physics-relevant stance model (sail smoothing, route hold, body/rig check) into a headless module; presentation only displays it | Right long-term; high effort; handling changes and needs retuning plus playtests |
| B | Accept and document the gap | No work; maneuver rubber-banding returns; ghosts drift |
| C | Make the presentation purely visual everywhere, dropping the feedback | Little code; removes tuned behavior players feel |
| D | Host runs the full presented rider for every rider | No behavior change; about 2.7 ms/tick for 8 riders at 60 Hz; physics stays tied to the animation rig and server needs rider assets |

**Decision (2026-09-29): option A.** Any resulting handling change counts as a
handling revision under `TASKS.md` task 5 and needs fresh playtest evidence.

**Resolution (A20 done, 2026-09-29).** `godot/physics/rider_stance.gd` now
holds the rider's body on the board: torso pose, foot steps, boom grips, hand
transfers around the mast, trick and recovery torso poses, and the swept
body/rig contact. It is a faithful port of the presentation's solver into
board-rig space, driven by an authored skeleton table (12 joints, 4 boom grips,
rig bases, 4 limb anchors). `rider_stance_test` checks that table against the
imported hero. `RiderSim` advances the stance every tick; `RiderPresentation`
only places meshes on the result and bends elbows and knees. A standalone
presentation (as in the rig tests) owns and advances its own stance.

Results:

- **Presented = headless.** Across the same 14 scenarios, a displayed rider and
  a headless rider now show zero position gap, zero sail-angle gap and
  identical event sequences. `rider_stance_test` keeps a 13 m/s tack with
  about 200 contact-blocked ticks as the regression check.
- **Handling unchanged.** Against the pre-port build, a 1,500-tick ride kept
  identical stages, foot support, grips and rails on every tick, with numeric
  differences around 1e-4 (0.02 at worst, just after a forced wipeout). The
  six-case rig replay kept its invariants; its metrics moved by under 1 mm and
  0.002° of heel, and boom-grip error fell from about 0.2 mm to 0.01 mm. The
  handling did not change, so no new playtest evidence is needed.
- **Cost.** In a tight loop a headless rider step is now 0.26 ms (was 0.047 ms
  without the stance; the stance alone is 0.19 ms), and a displayed one is 0.38
  ms (was 0.34). Interleaved with engine frames, headless steps measured 0.75 to
  1.4 ms. Eight host-side riders fit comfortably at 60 Hz, but the stance's
  hot loops (string-keyed joint lookups inside 24 fit iterations and the 1 cm
  sweeps) are the obvious target if the host gets tight.
- **Procedural fallback.** Without the authored GLB, the fallback rider now
  follows the same stance motion; its limbs keep the old suggestive
  steering/treading/climbing rotations.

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

The first-session milestone in `TASKS.md` is complete: the owner confirmed the
qualifying playtests and authorized closing A1 on 2026-10-01. Networking work
can proceed in dependency order. Feature ideas include:

1. **Ghost replays** of your best Windward Circuit lap: recorded `RiderIntent`
   stream plus weather seed, a few KB each.
2. **Real-physics bots** that must tack upwind, driving the same sim.
3. **Visible gusts** darkening the water where `WindField`'s gust band travels.
4. **Sail size choice** (fixed 6.2 m² today, `core/game_config.gd`).
5. **Daily seeded conditions** with a local best per seed.
6. **Courses as data** instead of code in `world_builder.gd`.
7. **Polish:** controller rumble on gusts/landings/catapults; photo mode.

## Action list

A1–A10, A20, A22 and A23 are complete. Remaining suggested order: A11 → A24 → rest.

| ID | Finding | Action | Status |
| --- | --- | --- | --- |
| A1 | Milestone | Run the three uncoached playtests in `godot/docs/FIRST_SESSION_PLAYTEST.md` | Done (owner-confirmed 2026-10-01) |
| A2 | F5 | Replace hard-coded `/tmp` test paths with `OS.get_environment("TMPDIR")` / `user://` | Done (`tests/test_temp.gd`) |
| A3 | F5 | Add `PASS` lines to the five silent tests | Done |
| A4 | F5 | Add a headless Godot GitHub Actions job running `validate.sh` | Done (`.github/workflows/validate.yml`); validation on `main` passed 2026-10-01 |
| A5 | F5 | Make `go.sh` reuse `validate.sh`'s Godot discovery | Done (`godot/scripts/find_godot.sh`) |
| A6 | F2 | Add `RiderIntent`; `WindSurfer` consumes one intent per tick and no longer reads `Input` | Done |
| A7 | F2 | Extract a headless `RiderSim` (maneuver, recovery, trim, landing, grind state) from `WindSurfer` | Done |
| A8 | F1 | Fix `LocalInputSource` edge loss: latch `jump`/`interact` between 30 Hz samples; host keeps edges until simulated | Done (`NetworkContract.INPUT_EDGES`) |
| A9 | F1 | Align network `sail` sign with `RiderIntent.sail` and carry grabs/signature | Done (protocol 2; `NetworkContract.fill_rider_intent`) |
| A10 | F1 | Run `RiderSim` on the host for every rider (and bots); remove the arcade model | Done (protocol 3 carries realism; see F1) |
| A11 | F1 | Sync weather snapshot + simulation clock; drop the multiplayer flat-water lock | Open (after A10) |
| A12 | F4 | Cache the grind-rail list; cache sailing tuning until settings change | Open |
| A13 | F4 | Drop the second telemetry deep copy; publish HUD telemetry at 20–30 Hz | Open |
| A14 | F3 | Split `GameHUD` into per-concern panels fed by one telemetry snapshot | Open |
| A15 | F5 | Single-process test runner with a shared base test class | Open |
| A16 | F6 | Move playtest evidence to Git LFS or release attachments; keep representative frames | Open (needs decision) |
| A17 | Ideas | Ghost replays from recorded `RiderIntent` streams | Open (after A7) |
| A18 | Ideas | Real-physics bots | Open (after A10) |
| A19 | Ideas | Visible gusts, sail size, daily seeds, courses as data, rumble, photo mode | Backlog |
| A20 | F7 | Move the physics-relevant stance model (sail smoothing, route hold, body/rig check) out of the presentation into a headless module (option A) | Done |
| A21 | Ideas | Prototype one selectable big-wave condition inspired by Interstellar's scale and Jaws/Peʻahi surfing, with physically rideable swells; scope in `todo-interstellar-like-jaws-waves.txt` | Backlog (milestone prerequisite complete) |
| A22 | Playtest | Investigate the sail disappearing during gameplay; establish reproduction steps, then fix and verify sail visibility | Done (ocean drew over the transparent canopy; ocean now draws first among transparents) |
| A23 | Playtest | After Rematch, the chase camera sits inside the sail for the countdown (owner recording 2026-10-02, 1.5–4.5 s); snap the camera behind the respawned rider | Done (respawn left the stance on the centreline inside the sail until the first tick; `RiderSim` now settles the spawn stance before the countdown is shown) |
| A24 | F1 | After a wipeout that starts mid-tack, recovery can leave the stance in a rig-contact deadlock (rider on the wrong side of the mast, sail stuck near 0°, until reset); fix the route restart in `RiderStance`/`RigBodyContact` | Open (handling change; needs playtest evidence) |
| A25 | Playtest | Rider arms/legs look unnatural (owner screenshot 2026-10-02): wishbone/upside-down-U legs from a bow-legged authored skeleton (knees wider than hips and feet) and knee IK; shorts read narrow-at-hip/wide-at-knee because rigid segments are posed and stretched by `RiderPresentation._pose_segment`; arms slightly uncanny (rigid segments, elbow pole). Tricks rotate whole limbs rigidly and pop back to IK. Decide between re-authoring the Blender rider (proportions, shorts, skinned mesh) and runtime fixes (pole vectors, no segment stretch, IK trick limbs with blends); verify with Animation Lab and gameplay renders on both tacks | Open |
| A26 | Playtest | Freeride ends too soon with session-complete results; keep it untimed until the rider deliberately chooses End session | Done (headless reproduction: automatic End session focus made Space/controller A finish the session; removed play-phase autofocus. Regression covers both jump inputs, a 24-hour activity-clock advance, and deliberate session ending; owner replay pending) |
