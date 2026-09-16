# Windfall Godot implementation contract

The game has one runtime under `godot/`; repository-level tools author its checked-in assets.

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

- `WindField.sample_at(world_position, simulation_time) -> WindSample` is the only wind lookup used by physics and presentation. The masthead windsock consumes that same player sample and never runs a decorative wind simulation.
- `SailingDynamics.resolve_true_wind(sample, gust_response)` resolves effective true wind, then `SailingDynamics.step(input: StepInput, output: StepOutput)` advances reusable typed state in deterministic force, boost, horizontal-velocity, and attitude order.
- `SailingDynamics.apply_external_wipeout(input, output, apparent_wind, sail_force_n)` is the one lifecycle-triggered physical exception: a trick-landing bail adds its real shove and heel impulse through the same attitude implementation while `WindSurfer` retains recovery state and feedback.
- `SailingDynamics` is an in-process module whose implementation hides force equations, coefficient curves, no-go and failed-tack thresholds, maximum-speed enforcement, and heel/roll/yaw clamps. `WindSurfer` owns Godot `Input`, sail trim, maneuver and recovery policy, vertical motion, collision and `move_and_slide()`, presentation coordination, and telemetry publication; it applies only the returned horizontal, boost, attitude, and diagnostic facts.
- `RiderPresentation` owns the local `VisualRig`, authored/procedural rig construction, limb anchors, sail and windsock response, trick/recovery poses, visual resets, grind-snap smoothing, and water-contact placement. `WindSurfer` supplies one reusable typed `Frame` to `advance(frame, delta)`; the frame is borrowed only during that call and contains presentation facts rather than gameplay objects. `WindSurfer` owns `RigBodyContact`, the board-local swept body/rig solve, supported contact load and fall decision. The rig adapter supplies authored reach constraints and consumes accepted transforms; `SailingDynamics` integrates its roll moment. Recovery timing remains in `WindSurfer`. `RecoveryFeedback` consumes the presentation module's water-contact callable in board-local coordinates.
- The player accepts a `WindField` through `configure(wind_field)` and publishes telemetry facts through `GameEvents.publish_telemetry(facts)`. `GameEvents` owns schema-v1 names, units, safe defaults, compatibility normalization, point-of-sail derivation, and weather activity; consumers observe only canonical detached snapshots through `telemetry_updated`.
- `WeatherDirector.bind_runtime(wind_field, presentation_observer)` owns canonical weather/condition replay and coalesced physical wind -> presentation -> passive observer order. Provider adapters satisfy the structural `get_snapshot()` plus `weather_changed` seam; `WindField` retains all spatial variation and `StyleDirector` only observes presentation snapshots.
- `WorldBuilder.configure(wind_field)` builds a complete procedural scene and exposes `get_spawn_transform()`.
- `StyleDirector.apply_current_style(world_root)` applies `GameSettings` without changing sailing realism.
- Authored board surfaces retain immutable per-instance PBR baselines; art-profile tinting must preserve shell, EVA, carbon, strap, hardware, and decal material distinctions rather than applying one broad override.
- `GameSettings` owns separate art style, graphics quality, and sailing realism values.
- `TutorialController` owns the first-ride presentation state machine. It advances only from canonical telemetry and completed gameplay events supplied by the HUD, caches legitimate early achievements without reordering lessons, and publishes detached snapshots with device- and realism-specific guidance. It never reads `Input`, mutates gameplay, or depends on elapsed time.
- `ActivityController` owns the detached `selection -> countdown -> play -> results` state model. `ActivityDirector` is its sole runtime coordinator and gates the course, freestyle, activity HUD, pause state, local bot authority, and explicit multiplayer connection handoff. UI nodes emit intent only.
- First Ride is the sole bounded composite-learning context: it labels its objective as gate practice and enables the existing course gate plus Freeride trick rules together so every tutorial step is physically available. Ordinary activity selections remain exclusive.
- `PlayerProfile` owns schema-v1 local records, settings, challenges, and cosmetic unlocks with atomic replacement, backup recovery, and safe missing/corrupt/future-version defaults. `ProfileDirector` alone translates canonical gameplay/settings events into profile mutations and restores the live course best and selections; `ProfileHUD` is presentation-only.
- `InputBindings` owns the curated schema-v1 remapping/deadzone record and prompt interpretation while `InputMap` remains runtime authority. `prompt_snapshot()` supplies detached labels for every curated binding; `primary_prompt(action, device, fallback)` chooses the first current binding for gameplay. Both use the same device, key, button and axis interpretation, including logical-key fallback when no physical key is present. `InputDirector` captures deliberate pressed discrete events or deflected controller axes, preserves the other device, persists accepted changes, refreshes prompt labels, and leaves built-in `ui_*` navigation outside the remappable catalog.
- `PlaytestSession` owns one anonymous schema-v1 first-session report. `PlaytestDirector` alone translates canonical gameplay events into immutable first-success times, saves reports locally on completion or explicit end, and never treats automated event coverage as human usability evidence.
- Gameplay runs at 60 physics ticks per second. Calculations use meters, seconds, kilograms, Newtons, and pascals where practical.
- `NetworkContract` is the only native wire/state schema. Clients send bounded intent dictionaries; the host advances authority at 30 Hz and emits schema-v1 snapshots at 20 Hz for up to eight riders.
- Hosting and joining are explicit runtime choices. Offline solo remains the startup default and never opens a listener.
- The host owns transforms, combat, damage, pickups, scores, respawns, Gale Run checkpoint order and penalties, Storm Crown scoring and hazards, and every Warboard move, duel, and outcome. Clients may predict only their local presentation and must reconcile to host snapshots.
- Native multiplayer is Godot-to-Godot over the bounded `NetworkContract` protocol.

## Acceptance gates

1. A headless project import and script parse completes without errors.
2. Wind samples are deterministic, continuous in space/time, and include base flow, periodic gusts, and bounded turbulence.
3. Sail drive uses apparent wind, angle of attack, lift/drag coefficients, projected sail area, and a credible upwind no-go zone; board response includes hydrodynamic drag, lateral resistance, planing, heel, and stability assistance selected by realism mode.
4. A playable run maps A/D to a physical left/right board pivot and W/S to pushing the sail away/pulling it toward the rider. Those inputs request no velocity directly: true/apparent wind, sail lift/drag, board/fin resistance, momentum, and rider response determine acceleration and yaw. It supports momentum-carrying tacks and gybes, a visible backwinded-sail catapult for poorly eased low-speed tacks, automatic water recovery, jump, boost, reset, a settings-aware action camera, a live side control map showing the four bindings plus wind-to-sail-to-result feedback, a reduced-motion-aware masthead windsock whose direction, droop, extension, inflation, and flutter reflect the shared local true-wind sample, telemetry, and a timed seven-gate course with active-gate guidance and session personal bests.
5. Coastal Ink, Natural Realism, and Stormglass styles plus Performance/Balanced/High quality and Accessible/Balanced/Simulation sailing are selectable at runtime.
6. Checked-in Blender art is reproducible from repository generators, remains presentation-only, stays within its manifest budget, and preserves deterministic Godot collision plus procedural fallbacks. No third-party art or sound assets are required.
7. The first-ride tutorial observes acceleration, trim, turning, a completed tack, wipeout recovery, a cleared gate, and a landed trick in order; it can be skipped, restarted, replayed from settings, and expanded for optional technique detail while adapting prompts to the active input device and sailing realism.
8. Startup presents Freeride, Windward Circuit, Gale Run, Storm Crown, and Warboard with objectives and player requirements. Supported modes run solo with bots or continue to explicit host/join setup, and only the selected activity's rules and HUD are active through countdown, play, results, rematch, or exit.
9. A local-only profile retains settings, Rider Lab choices, course bests, and the freestyle high score across launches. Three explicit challenges unlock existing cosmetics, progress is inspectable in game, and reset requires a separate confirmation action.
10. Every sailing, trick, combat, menu, and Warboard interaction has a gamepad path. Steering and sail trim are analog with configurable paired dead zones; curated discrete actions can be remapped/reset while keyboard and mouse remain available, and visible prompts follow the last-used device and live bindings.
11. The default HUD retains essential navigation, progress, speed, trim, point-of-sail, and maneuver feedback while advanced sailing diagnostics require the persistent Instrumented HUD setting. Anonymous local playtest reports record all six first-session milestones; handling/tutorial tuning requires repeated evidence from at least three uncoached new-player sessions.
