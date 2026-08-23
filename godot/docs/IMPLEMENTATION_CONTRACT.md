# Windfall Godot implementation contract

The Godot port is additive under `godot/`; the TypeScript browser implementation is not modified.

## Runtime boundaries

- `core/` and the root `project.godot`, `main.gd`, and `main.tscn` are integration-owner files.
- `physics/` owns deterministic, spatially coherent wind sampling and force calculations in SI units.
- `player/` owns the windsurfer body, input, board/sail presentation, camera rig, jumping, reset, and telemetry emission.
- `world/` owns procedural water/islands, course landmarks, collisions, lighting, and wind visualization.
- `styles/` owns visual profiles and application of art/quality settings.
- `ui/` and `audio/` own the HUD, settings, onboarding, accessibility feedback, and synthesized sound.
- `tests/` contains headless deterministic tests and integration smoke checks.
- `network/` owns the native peer transport, protocol validation, host/client lifecycle, detached snapshots, and remote-rider presentation. Peer 1 is always the authority.
- `gameplay/combat/` owns weapon validation, ammunition, cooldowns, projectiles, damage, elimination, and respawn state.
- `gameplay/modes/` owns Gale Run, Storm Crown, and Warboard rules and state transitions. It never reads local `Input` or trusts a client-authored result.

## Cross-module interfaces

- `WindField.sample_at(world_position, simulation_time) -> WindSample` is the only wind lookup used by physics and presentation.
- `SailingDynamics.resolve_true_wind(sample, gust_response)` resolves effective true wind, then `SailingDynamics.step(input: StepInput, output: StepOutput)` advances reusable typed state in deterministic force, boost, horizontal-velocity, and attitude order.
- `SailingDynamics.apply_external_wipeout(input, output, apparent_wind, sail_force_n)` is the one lifecycle-triggered physical exception: a trick-landing bail adds its real shove and heel impulse through the same attitude implementation while `WindSurfer` retains recovery state and feedback.
- `SailingDynamics` is an in-process module whose implementation hides force equations, coefficient curves, no-go and failed-tack thresholds, maximum-speed enforcement, and heel/roll/yaw clamps. `WindSurfer` owns Godot `Input`, sail trim, maneuver and recovery policy, vertical motion, collision and `move_and_slide()`, presentation, and telemetry publication; it applies only the returned horizontal, boost, attitude, and diagnostic facts.
- The player accepts a `WindField` through `configure(wind_field)` and publishes telemetry facts through `GameEvents.publish_telemetry(facts)`. `GameEvents` owns schema-v1 names, units, safe defaults, compatibility normalization, point-of-sail derivation, and weather activity; consumers observe only canonical detached snapshots through `telemetry_updated`.
- `WeatherDirector.bind_runtime(wind_field, presentation_observer)` owns canonical weather/condition replay and coalesced physical wind -> presentation -> passive observer order. Provider adapters satisfy the structural `get_snapshot()` plus `weather_changed` seam; `WindField` retains all spatial variation and `StyleDirector` only observes presentation snapshots.
- `WorldBuilder.configure(wind_field)` builds a complete procedural scene and exposes `get_spawn_transform()`.
- `StyleDirector.apply_current_style(world_root)` applies `GameSettings` without changing sailing realism.
- Authored board surfaces retain immutable per-instance PBR baselines; art-profile tinting must preserve shell, EVA, carbon, strap, hardware, and decal material distinctions rather than applying one broad override.
- `GameSettings` owns separate art style, graphics quality, and sailing realism values.
- Gameplay runs at 60 physics ticks per second. Calculations use meters, seconds, kilograms, Newtons, and pascals where practical.
- `NetworkContract` is the only native wire/state schema. Clients send bounded intent dictionaries; the host advances authority at 30 Hz and emits schema-v1 snapshots at 20 Hz for up to eight riders.
- Hosting and joining are explicit runtime choices. Offline solo remains the startup default and never opens a listener.
- The host owns transforms, combat, damage, pickups, scores, respawns, Gale Run checkpoint order and penalties, Storm Crown scoring and hazards, and every Warboard move, duel, and outcome. Clients may predict only their local presentation and must reconcile to host snapshots.
- Native multiplayer is Godot-to-Godot. It ports the browser behavior and trust model; it does not make the existing TypeScript WebSocket protocol wire-compatible.

## Acceptance gates

1. A headless project import and script parse completes without errors.
2. Wind samples are deterministic, continuous in space/time, and include base flow, periodic gusts, and bounded turbulence.
3. Sail drive uses apparent wind, angle of attack, lift/drag coefficients, projected sail area, and a credible upwind no-go zone; board response includes hydrodynamic drag, lateral resistance, planing, heel, and stability assistance selected by realism mode.
4. A playable run supports speed-dependent rail steering, manual sail trim, momentum-carrying tacks and gybes, a visible backwinded-sail catapult for poorly eased low-speed tacks, automatic water recovery, jump, boost, reset, a settings-aware action camera, player-up speed/gust/direction-reactive wind cues that disappear in calm air, telemetry, and a timed seven-gate course with active-gate guidance and session personal bests.
5. Coastal Ink, Natural Realism, and Stormglass styles plus Performance/Balanced/High quality and Accessible/Balanced/Simulation sailing are selectable at runtime.
6. Checked-in Blender art is reproducible from repository generators, remains presentation-only, stays within its manifest budget, and preserves deterministic Godot collision plus procedural fallbacks. No third-party art or sound assets are required.
