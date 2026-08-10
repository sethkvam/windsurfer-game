# Windfall — Godot vertical slice

This is an additive, single-player Godot interpretation of Windfall. It lives beside the browser multiplayer version and focuses on the part that benefits most from a native physics loop: readable, physically grounded windsurfing with runtime-selectable art and realism.

Everything in the scene—including the arena, rider, sail, water, wind cues, interface, and audio—is generated in code. No imported assets, plugins, accounts, or network services are required.

## Run it

The project was validated with Godot 4.6.2. From the repository root:

```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot
```

Or import `godot/project.godot` in the Godot project manager and press **F6**/**Run Project**.

Controls:

| Input | Action |
| --- | --- |
| A / D or left / right | Steer the board |
| W / S or up / down | Sheet the sail in / out |
| Space | Jump |
| Shift | Boost while charge remains |
| R | Reset to the launch point |
| Escape | Open settings |
| 1 | Cycle art direction |
| 2 | Cycle graphics quality |
| 3 | Cycle sailing realism |

The HUD shows board speed, true and apparent wind, sail trim, drive force, heel, planing, point of sail, and a wind compass. A seven-gate loop, two launch ramps, reef boundary, four islands, and lighthouse make the 350-meter arena easy to read.

## Wind and sailing model

`WindField.sample_at(position, time)` is the single source for both forces and visible wind streaks. It combines a prevailing flow with height shear, a travelling periodic gust band, gust veer, and bounded low-frequency Fourier turbulence. The field is analytic and deterministic, so it is continuous in space and time and independent of frame rate.

The 60 Hz sailing loop uses:

- apparent wind (`true wind - board velocity`);
- dynamic pressure, projected sail area, angle of attack, lift and drag coefficient curves, and post-stall loss;
- a credible upwind no-go zone rather than omnidirectional acceleration;
- longitudinal hydrodynamic drag, lateral resistance and leeway;
- reduced wetted area through the planing transition;
- sail-force heel, stability response, gravity, jumping, and landing;
- SI-oriented tuning: meters, seconds, kilograms, newtons, and pascals where practical.

This is a gameplay simulation, not certified marine-engineering software. It intentionally caps extreme speed and retains a small amount of stability help in the default mode.

## Phase 2 options

The settings keep three concerns independent:

- **Art direction:** Coastal Ink uses graphic outlines and the original warm/coral palette; Natural Realism uses restrained marine colors and rough PBR-like surfaces; Stormglass uses violet fog, emissive accents, and high cinematic contrast.
- **Graphics:** Performance, Balanced, and High change wind-streak counts, particle budgets, and shadows without changing the wind field or course.
- **Sailing realism:** Accessible adds strong trim/stability assistance and gentler gust response; Balanced is the default physically grounded handling; Simulation requires manual trim, retains minimal stability help, applies full gust response, and enforces the no-go zone strictly.

Reduced motion lowers water displacement and animated wind density. High readability enlarges interface text and strengthens information backing.

## Validate it

```bash
./godot/scripts/validate.sh
```

The validation script runs deterministic force tests, player construction/reset/telemetry checks, procedural-world structure checks, all style/quality independence checks, the fully composed scene smoke test, and a short main-scene runtime.

## Layout

- `core/` — shared units, settings, and event seams.
- `physics/` — deterministic wind and sail/board force models.
- `player/` — windsurfer controller, procedural rig, and spring camera.
- `world/` — procedural arena, animated water, collisions, and wind visualization.
- `styles/` — three art profiles and quality application.
- `ui/` and `audio/` — telemetry/settings and synthesized sound.
- `tests/` — headless deterministic and integration checks.

## Current boundary

The Godot slice is a complete local sailing playground, not yet a port of the browser version's WebSocket multiplayer, combat, Gale Run, Storm Crown, or Warboard. The browser implementation remains the feature-complete multiplayer reference; this directory establishes the native physics, world, and presentation foundation those systems can be ported onto later.
