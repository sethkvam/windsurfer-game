# Windfall — Godot vertical slice

This is the native Godot interpretation of Windfall. It combines the deeper 60 Hz sailing playground with an explicit host-authoritative multiplayer layer, combat, bots, Gale Run, Storm Crown, and Warboard while retaining runtime-selectable art and realism.

Physics, collisions, course layout, water, wind cues, interface, and audio remain authored in code. A small checked-in Blender/GLB set now supplies the hero windsurfer, beacon, gates, buoys, and reef rocks; each has a procedural Godot fallback, and Blender is not required to run the game. The freeride board uses a sculpted rocker and rails, segmented EVA traction, padded straps, mast-track hardware, swept carbon fin, rail paint, deck graphics, and physically differentiated PBR finishes without changing the authoritative collision. Solo play requires no account or network service; native multiplayer is an explicit direct host/join action.

## Run it

The project was validated with Godot 4.7.1. From the repository root:

```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot
```

Or import `godot/project.godot` in the Godot project manager and press **F6**/**Run Project**.

The main objective is the **Windward Circuit**. Follow the cyan beacon through all seven gates in order. Gate 1 starts the clock, gate 7 completes the lap, and the HUD keeps the best time for the current play session. Pressing R cancels an active attempt while preserving that session best. A parallel freestyle layer rewards using ramps and rails without replacing the sailing line: attempted trick score stays pending until a clean water landing, while a bail loses the unbanked points.

Controls:

| Input | Action |
| --- | --- |
| A / D or left / right | Apply rail/weight pressure to carve; in the air, spin; while grinding, correct balance |
| W / S or up / down | Sheet the sail in / ease it out; in the air, flip |
| Q / E | Hold a left- or right-side grab while airborne |
| F | Perform the original full-flow signature move when the Flow meter is ready |
| Space | Jump; press again while grinding to pop off the rail |
| Shift | Boost while charge remains |
| C | Pause and open the Rider Lab for outfit, helmet, skin tone, board livery, and sail livery |
| R | Immediately reset to the launch point (optional recovery shortcut) |
| Escape | Pause and open settings |
| 1 | Cycle art direction |
| 2 | Cycle graphics quality |
| 3 | Cycle sailing realism |
| F2 | Open or close the native multiplayer lobby |
| Left mouse | Fire the selected weapon outside the sanctuary; fire during a Warboard action duel |
| Tab | Cycle weapon |
| X | Reload |

There is no separate maneuver button. To tack, build a little speed on a close-hauled course, hold A or D to carve into the wind, ease the sail as the bow crosses the wind, then sheet in on the new tack. Entering the no-go zone too slowly while keeping the sail loaded can backwind the rig and catapult the rider into the water. Recovery continues automatically: the rider catapults, treads water, climbs back aboard, and returns sailing-ready at the same spot. Press R only when you want the optional immediate reset to the launch point. Accessible sailing allows more recovery time, while Simulation expects an earlier ease. To gybe, start on a broad reach and keep carving through dead downwind while easing the sail for the boom hand-over. The HUD reports port/starboard tack and shows `tacking`, `gybing`, or the current recovery phase during the transfer.

## Native multiplayer, combat, and modes

The project still starts completely offline. Press **F2** and choose one of these explicit paths:

1. On the host, enter a rider name, color, room, and port (default `8910`), then choose **Host**.
2. On another running Godot copy, enter the host address, the same port and room, then choose **Join**. Use `127.0.0.1` for a second copy on the same Mac or the host's LAN/VPN address from another device.
3. Use **Go offline** to close the owned listener/connection and return to the unchanged solo playground.

The host is peer 1 and owns the room at 30 simulation ticks per second. Clients send bounded input and actions; the host owns remote transforms, weapon validation, ammunition, cooldowns, projectiles, damage, pickups, elimination, three-second respawns, scores, race progress, Storm Crown hazards, and every Warboard move and duel. Schema-v1 snapshots replicate at 20 Hz. Remote riders interpolate authored presentation without creating cameras, audio players, or authoritative collision. A Squall bot keeps a one-human host playable and yields its room slot when another human joins; Warboard also seats a deterministic bot when only one human is available.

Combat is quiet inside the 52-meter sanctuary. Sail outside it before using the Zephyr Rifle; weapon pickups in the world unlock Coral Scatter and Gale Orb ammunition. Health, ammunition, selected weapon, mode phase, and the authoritative score appear in the multiplayer HUD.

Mode buttons live in the F2 panel:

- **Gale Run** uses the native seven-gate route with a shared countdown, ordered checkpoint enforcement, missed-gate penalties, session bests, and host-owned finish results.
- **Storm Crown** scores riders in a moving 34-meter zone for 45 seconds and applies deterministic warned gust/wave impacts from the host.
- **Warboard** is a complete 5×5 tactical match. Select a piece and destination in the board panel; legal captures enter a replicated action duel using A/D and W/S to move and left mouse to fire. Crown elimination ends the match.

This is direct Godot-to-Godot WebSocket multiplayer, not wire compatibility with the TypeScript browser protocol. There is no matchmaking, relay, NAT traversal, account service, or automatic TLS certificate provisioning. Internet play therefore requires a deliberately configured reachable host, such as an approved VPN or port-forwarding setup; do not expose an untrusted listener casually.

For freestyle play, approach a ramp or raised rail with speed. Spins, flips, Sail Grab (Q), Fin Reach (E), and Rig Transfer (Q+E) can be combined in one air. Repeating the exact same named trick earns progressively less, encouraging varied lines. The Flow meter grows through clean landings and rail control; full Flow unlocks the original Storm Orbit signature and a bounded boost reward. Rail balance is readable in the HUD and corrected with A/D. Space deliberately exits a rail, making transfers and clean landings player-controlled. Four routes provide a difficulty ramp: Harbor Primer, the two-piece West Launch Relay, the rising Crosswind Kink, and the expert Stormhook Traverse. Customization in the Rider Lab is presentation-only: it updates the real rider/equipment materials live while leaving wind, collision, balance, speed, and scoring unchanged.

The HUD leads with the current gate, distance, lap time, progress, session best, and event confirmations, then retains the deeper sailing telemetry: board speed, true and apparent wind, sail trim, drive force, heel, planing, point of sail, and an animated player-up wind compass with speed, gust state, and cardinal `FROM` direction. The player publishes raw simulation facts through `GameEvents.publish_telemetry`; that event seam normalizes one schema-v1 observation, derives point of sail and weather activity once, and supplies the same detached snapshot to the HUD, audio, and weather-condition runtime. A dedicated freestyle card distinguishes pending score from banked total, exposes combo and Flow, and adds a balance meter only while grinding. The rider's forward POV stays fixed at the top while the map, cardinals, and wind arrows rotate underneath it. World streak length, travel, brightness, and pulse follow the locally sampled wind; calm samples show no arrows or streaks rather than inventing a fallback direction. A seven-gate loop, two launch ramps, reef boundary, four islands, and a detailed windward beacon make the 350-meter arena easy to read. Paired wake ribbons and GPU spray scale with speed, planing, boost, and airborne state. The sail canopy visualizes live apparent-wind pressure, gust strength, and sheet tension without feeding back into physics. Wipeouts add dedicated water-entry, treading, and reboard effects plus synthesized audio; tricks, rail locks, and clean freestyle landings have cached procedural cues and bounded chase-camera emphasis.

## Weather, wind, and sailing model

The active weather snapshot is the authoritative macro wind regime. It supplies bounded wind speed, meteorological `FROM` direction, gust strength and period, direction variation, and turbulence. `WindField.set_weather(snapshot)` moves toward that regime smoothly so a provider update cannot create an instantaneous force impulse. `WindField.sample_at(position, time)` remains the single source for both sailing forces and visible wind streaks. It combines the current regime with height shear, a travelling periodic gust band, gust veer, and bounded low-frequency Fourier turbulence. The field is analytic and deterministic, so identical fixed-time samples and fixed-step simulations remain reproducible.

`SailingDynamics.resolve_true_wind(sample, gust_response)` resolves each sampled wind before `WindSurfer` fills reusable typed `SailingDynamics.StepInput` and `SailingDynamics.StepOutput` instances and calls `SailingDynamics.step(input, output)` once per physics tick. The in-process module follows one deterministic order: apparent wind and sail/board forces, rider and board moments, boost gating and charge, capped horizontal velocity, then water or airborne heel/roll/yaw integration. Its implementation hides the force equations and handling thresholds while returning the complete next horizontal and attitude state plus diagnostics.

`WindSurfer` retains Godot `Input`, sail trim, maneuver and recovery policy, vertical motion, collision and `move_and_slide()`, presentation, and telemetry publication. It applies the returned horizontal velocity, boost state, heel, rates, and yaw delta during the physics tick, keeping engine and gameplay lifecycle knowledge outside the sailing module's seam.

The 60 Hz sailing loop uses:

- locally sampled true wind and apparent wind (`true wind - board velocity`);
- dynamic pressure, projected sail area, angle of attack, lift and drag coefficient curves, and post-stall loss;
- a credible upwind no-go zone rather than omnidirectional acceleration;
- sail force applied through the rig's center of effort, producing drive plus roll and yaw moments;
- longitudinal board drag plus fin/lateral resistance and leeway, including a resisting yaw moment;
- reduced wetted area through the planing transition;
- rider weight shift and righting moment opposed to sail heel, with bounded stability assistance according to realism mode;
- moment-driven heel and speed-dependent yaw, momentum-carrying tacks and gybes, progressive sail-side transfer, gravity, jumping, and landing;
- SI-oriented tuning: meters, seconds, kilograms, newtons, and pascals where practical.

In short, the force path is `weather -> true wind -> apparent wind -> sail lift/drag -> board and fin resistance -> rider righting and steering -> acceleration, heel, yaw, or overload`. Easing the sail reduces both useful drive and rig load; stronger wind raises dynamic pressure quadratically, so squalls demand earlier trim and weight response. Weather presentation and wind physics read the same sanitized snapshot, while `WindField` remains the sole spatial wind authority.

This is a gameplay simulation, not certified marine-engineering software. It intentionally caps extreme speed and retains a small amount of stability help in the default mode.

## Presentation and handling options

The settings keep three concerns independent:

- **Art direction:** Coastal Ink uses graphic outlines and the original warm/coral palette; Natural Realism uses restrained marine colors and rough PBR-like surfaces; Stormglass uses violet fog, emissive accents, and high cinematic contrast.
- **Graphics:** Performance, Balanced, and High change wind-streak counts, particle budgets, shadows, repeated-prop LOD ranges, and 3D multisample coverage without changing the wind field or course. High uses 4x MSAA to keep fine board rails and hardware crisp.
- **Sailing realism:** Accessible adds strong trim/stability assistance and gentler gust response; Balanced is the default physically grounded handling; Simulation requires manual trim, retains minimal stability help, applies full gust response, and enforces the no-go zone strictly.

Reduced motion lowers water displacement, shoreline flow, sail flutter, wake/spray activity, animated wind density, camera FOV change, banking, and impact impulses. Camera impact feedback can also be disabled independently, and master volume is adjustable from the pause menu. High readability enlarges interface text and strengthens information backing. The ocean uses multi-scale directional displacement, reconstructed normals, Fresnel response, crest foam, scene-depth shoreline foam, and sun glint while retaining each profile's palette.

## Model textures and local weather

Each art direction has an original analytic texture pack for five atlases: `hero_board`, `hero_sail`, `hero_rider`, `course_trim`, and `reef`. Every atlas has `basecolor`, OpenGL tangent-space `normal`, packed `orm` (R ambient occlusion, G roughness, B metallic), `customization` (RGB primary/secondary/accent tint weights), and `condition` (RGB wetness/salt-and-dirt/abrasion susceptibility) maps. The shipping integrated-GPU pack uses 1024px hero atlases and 512px course/reef atlases; the same runtime contract reserves a future High tier at 2048px and 1024px. Missing maps retain the authored material fallback. See `tools/blender/README.md` for the deterministic rebuild commands and complete channel contract.

Local weather is offline and deterministic by default, cycling through clear, overcast, rain, and squall snapshots from an explicit seed and supplied game time. Each sanitized snapshot drives both presentation and the target macro wind regime; the spatial `WindField` applies the transition and continues to generate coherent gusts and turbulence. New equipment starts exactly pristine; wetness, salt, sun fade, and abrasion then respond gradually to bounded weather and activity. Only those four equipment-condition values are saved locally in `user://equipment_condition.json`. The save never contains location, weather-source, or provider-specific data.

`WeatherDirector` is the weather authority module. `bind_runtime(wind_field, presentation_observer)` immediately replays one sanitized weather/condition pair, then preserves physical wind → presentation → passive observer order for every coalesced update. The offline simulation and plain-Node test stand-ins satisfy the same structural provider seam through `get_snapshot()` plus `weather_changed`; there is no shallow provider base class. A future real-world adapter must remain an explicit opt-in replacement and cannot make location or network access part of the default runtime. Regardless of adapter, sanitized wind values enter sailing only through `WindField`; weather cannot bypass it to mutate collision, controls, or scoring.

## Validate it

```bash
./godot/scripts/validate.sh
```

The validation script runs deterministic wind-regime transitions, sail/board/rider moment checks, cross-weather sailing integration, native protocol/transport trust checks, authoritative combat, Gale Run, Storm Crown, complete Warboard rules and duels, room integration, multiplayer UI/input seams, force and recovery tests, freestyle scoring/flow and rail interaction, authored grind-course contracts, Rider Lab material isolation, ordered course timing, camera accessibility and impulse checks, recovery audiovisual feedback, Blender GLB import/hierarchy and board-quality checks, per-surface PBR styling, authored-player and VFX construction, world structure, style/quality independence, the fully composed scene smoke test, and a short main-scene runtime.

## Layout

- `core/` — shared units, settings, and event seams.
- `physics/` — deterministic wind and sail/board force models.
- `assets/models/` — runtime Blender GLBs plus deterministic manifests/import settings.
- `player/` — windsurfer and freestyle controllers, rider customization, authored/procedural visual fallback, reactive sail, wake/spray, and spring camera.
- `gameplay/` — local course/freestyle systems plus host-owned room, combat, Gale Run, Storm Crown, and Warboard authority.
- `network/` — bounded protocol, explicit native host/client lifecycle, local input intent, reconciliation, and remote-rider presentation.
- `world/` — deterministic arena/collisions, spatial MultiMesh prop batching/LOD, animated ocean, and wind visualization.
- `styles/` — three art profiles and quality application.
- `ui/` and `audio/` — telemetry/settings and synthesized sound.
- `tests/` — headless deterministic and integration checks.

Blender generator scripts, audited MCP setup, and editable `.blend` sources live in the repository-level `tools/blender/` directory. See its README and `docs/BLENDER_GRAPHICS_ORCHESTRATION.md` for the reproducible asset contract and small-team execution prompt.

## Current boundary

The Godot port now covers the browser reference's multiplayer trust model, combat loop, solo bot support, Gale Run, Storm Crown, and complete Warboard match. Its wire protocol and movement implementation are native rather than browser-compatible: the host uses the real Godot rider as local authority and a bounded deterministic solver for remote riders, while clients predict with the deeper sailing controller and reconcile to host snapshots. Direct-network operational hardening, matchmaking/relay services, WAN security, gamepad/mobile controls, and release certification remain outside this local vertical slice.
