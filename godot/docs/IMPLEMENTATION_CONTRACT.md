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

## Cross-module interfaces

- `WindField.sample_at(world_position, simulation_time) -> WindSample` is the only wind lookup used by physics and presentation.
- The player accepts a `WindField` through `configure(wind_field)` and emits telemetry through `GameEvents.telemetry_updated`.
- `WorldBuilder.configure(wind_field)` builds a complete procedural scene and exposes `get_spawn_transform()`.
- `StyleDirector.apply_current_style(world_root)` applies `GameSettings` without changing sailing realism.
- Authored board surfaces retain immutable per-instance PBR baselines; art-profile tinting must preserve shell, EVA, carbon, strap, hardware, and decal material distinctions rather than applying one broad override.
- `GameSettings` owns separate art style, graphics quality, and sailing realism values.
- Gameplay runs at 60 physics ticks per second. Calculations use meters, seconds, kilograms, Newtons, and pascals where practical.

## Acceptance gates

1. A headless project import and script parse completes without errors.
2. Wind samples are deterministic, continuous in space/time, and include base flow, periodic gusts, and bounded turbulence.
3. Sail drive uses apparent wind, angle of attack, lift/drag coefficients, projected sail area, and a credible upwind no-go zone; board response includes hydrodynamic drag, lateral resistance, planing, heel, and stability assistance selected by realism mode.
4. A playable run supports speed-dependent rail steering, manual sail trim, momentum-carrying tacks and gybes, a visible backwinded-sail catapult for poorly eased low-speed tacks, automatic water recovery, jump, boost, reset, a settings-aware action camera, player-up speed/gust/direction-reactive wind cues that disappear in calm air, telemetry, and a timed seven-gate course with active-gate guidance and session personal bests.
5. Coastal Ink, Natural Realism, and Stormglass styles plus Performance/Balanced/High quality and Accessible/Balanced/Simulation sailing are selectable at runtime.
6. Checked-in Blender art is reproducible from repository generators, remains presentation-only, stays within its manifest budget, and preserves deterministic Godot collision plus procedural fallbacks. No third-party art or sound assets are required.
