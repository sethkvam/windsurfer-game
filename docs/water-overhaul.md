# Water overhaul and first person — 12 September 2026

For subsequent turning-probe and rough-water rider improvements, see
[Rough-water board contact and rider motion](rough-water-rider.md).

Inspired by [Thomas Ricouard's Sunwake video](https://x.com/Dimillian/status/2096863961203220741/video/1): overlapping swells, uneven crests, reflected light across the sea, water contact, and an immersive low viewpoint. The reference was inspected in the browser, including its chase and first-person views. This is an original implementation in Windfall's existing Godot simulation.

## Play

Press **V** or **right-stick click** to switch Chase / First Person. Both controls are remappable. Settings → **View** provides the same selection. Settings → **Sea condition** cycles Flat Water, Gentle Chop, and **Rolling Swell**. New profiles start with Rolling Swell; older profiles retain their saved selection. Both settings persist locally. During native UI verification, this machine's saved choices were set to Rolling Swell and First Person.

The eye follows the rider's head position with a stable horizon and limited pitch. The board, sail, boom, arms and hands remain visible. The local camera excludes head/helmet/neck interiors; other cameras retain those meshes. Jumps retain the eye view with stable orientation. Wipeout recovery temporarily uses chase, then restores the selected view. Reduced motion removes pitch feedback and impacts and softens vertical tracking. The settings panel scrolls and follows keyboard/controller focus on smaller windows.

## Water and force ownership

`WaveSurface` owns six deterministic traveling components: two longer swells and four crossed chop components, with wavelengths approximately 41, 24, 15, 9.4, 7.6, and 5.1 metres. Their angular frequencies follow deep-water dispersion. A bound second harmonic narrows the crests and broadens the troughs. Gentle Chop applies 22% amplitude; Rolling Swell applies full amplitude. Interrupted two-second sea transitions preserve height and fluid velocity, and slow weather-driven direction changes remain continuous. Flat Water remains exactly flat with zero fluid velocity.

The sampler returns height, gradient, the time derivative of height, and horizontal orbital flow. Fluid vertical velocity obeys `v.y = dh/dt + u.dot(gradient)`. This keeps buoyancy's normal closing speed consistent with the surface moving underneath the board. `BoardContact` samples bow/stern/rails, integrates heave and pitch, and supplies rail slope/rate to the existing roll owner. It also supplies mean water velocity and downhill wave-face acceleration. `SailingDynamics` uses water-relative velocity for drag, planing, fin response and steering; the wave-face force applies only during water contact. Recovery drifts with the moving water. The CharacterBody retains collisions, heading, jumps, rails, landing policy, and scoring.

The ocean and wake ribbons share generated shader functions and the simulation clock. Shader shading adds fine ripples, patchy crest/shore foam, depth tint, Fresnel sky response, and sun highlights in world coordinates. Coastal Ink uses faceted shading; Natural Realism and Stormglass use smooth normals. The mesh retains a 0.625 m grid throughout the 350 m arena and progressively widens cells beyond it to extend the horizon past 1.6 km. Visual settings never change the physical sea.

## Captures

Original Gentle Chop at the same gameplay camera:

![Original water](playtests/water-overhaul/before.png)

Rolling Swell with the revised renderer:

![Revised chase view](playtests/water-overhaul/chase.png)

First person:

![First-person view](playtests/water-overhaul/first-person.png)

[Six-second first-person replay](playtests/water-overhaul/first-person.mp4) — recorded from 360 actual engine physics ticks at a fixed 60 Hz, encoded at 30 fps. Frame readback takes longer than six wall-clock seconds; playback follows simulation time. This is an agent-driven replay.

Additional views: [head seas](playtests/water-overhaul/head-seas.png), [Coastal Ink](playtests/water-overhaul/coastal-ink.png), [Stormglass](playtests/water-overhaul/stormglass.png), [automatic recovery](playtests/water-overhaul/recovery.png).

## Verification

- **51 regression scripts plus main-scene smoke passed.** Initial full pass: 36.65 s. Final pass after the water-relative steering correction and scrolling settings panel: 80.18 s on this host. The latter timing includes concurrent rendering and is not a test-speed benchmark.
- Analytic derivatives matched finite differences within 0.000370 across three sea states, multiple positions, weather turns, and session times up to one hour. The moving-surface boundary, interrupted transitions, exact flat output, current-relative drag/steering, and removal of airborne wave force are asserted.
- Five minutes of full-swell resting buoyancy remained bounded: maximum absolute centre-to-water clearance **0.1095 m**. Gentle Chop's corresponding bound was **0.0562 m**. Flat resting error converged below **0.00001 m**.
- GPU geometry readback: **2,916 comparisons** across three sea states, a translated mesh, and three session times. Maximum physics/render height difference: **0.01590 m**, including mesh interpolation and 8-bit readback.
- The rolling-swell runtime test checks no passive resting score, exactly one impact per deliberate jump, recovery completion, rail acquisition/pop, ramp collisions, reset, pause/resume, weather continuity, visual-setting invariance, and the network flat-water lock. Three jump impacts measured roughly 5.0–6.6 m/s; transient landing immersion reached 0.29 m and recovered.
- **84 engine-tick sailing trials**, 12 simulated seconds each: three realism modes × flat/full swell × fourteen wind/heading/maneuver cases. First sweep: **107.20 s**. The three full-swell batches were rerun in **62.53 s** after correcting fin/steering speed to use water-relative velocity. Raw final results are beside this document's captures; numerical summary follows below.
- **12 native rendered replay cases** completed in **78.28 s**: head/following/beam seas, jump, recovery, three styles, chase, first person, reduced-motion first person, first-person recovery, and flat water. All finished finite, aboard, and out of recovery. Peak pitch in this replay was 13.2 degrees.
- Native UI: selected Freeride, toggled with **V**, opened Settings, selected Rolling Swell, confirmed First Person, and scrolled to the bottom controls at a 640 × 400 content window. Gamepad bindings and remapping are covered automatically; a physical controller was not used.

### Sailing matrix

| Realism | Flat beam speed | Swell beam speed | Peak swell pitch | Swell airborne ticks |
| --- | ---: | ---: | ---: | ---: |
| Accessible | 13.50 m/s | 13.04 m/s | 14.32° | 32 / 10,080 |
| Balanced | 11.87 m/s | 11.62 m/s | 13.93° | 27 / 10,080 |
| Simulation | 9.97 m/s | 9.43 m/s | 12.87° | 6 / 10,080 |

Airborne counts cover each mode's fourteen full-swell trials and include obstacle contact. Centre clearance peaked at 0.73 m and briefly dipped to −0.13 m in the sailing matrix; deliberate-jump immersion is reported separately above. Raw [matrix summary](playtests/water-overhaul/matrix-summary.json) and individual trial JSON files retain wind, maneuver, recovery, collision, and speed observations.

### Native rendering cost

Apple M3 Pro, Godot 4.7.1 Compatibility, Natural Realism / Balanced, 1280 × 800, fixed 67-degree camera, vsync disabled, 120 warm-up + 600 measured frames. Each final measurement ran separately from the suite.

| Metric | Original Gentle Chop | Revised Rolling Swell |
| --- | ---: | ---: |
| Mean frame | 13.19 ms | 16.59 ms |
| Median | 13.57 ms | 16.30 ms |
| 95th percentile | 17.73 ms | 19.41 ms |
| Draw calls | 480 | 480 |
| Rendered primitives | 704,384 | 811,656 |

The measured mean increase is **3.39 ms / 25.7%**. This includes the denser sea model, per-pixel shading, shared wake displacement and extended horizon; it is a local benchmark rather than a cross-device guarantee. Raw [before](playtests/water-overhaul/water-overhaul-perf-before.json) and [after](playtests/water-overhaul/water-overhaul-perf-after.json) results are retained.

## Boundaries

This remains an analytic height-field sea with buoyancy probes and bounded sailing forces. It does not simulate overturning breakers, shallow-water refraction, fluid-volume conservation, or a rigid-body hull. Crest foam is shading, and water orbital motion is an analytic approximation. Fast full-swell crossings may briefly launch off a crest; the existing jump/landing policy handles those events. Calm resting wave motion does not farm score.

Since A11, online play uses the host's sea condition, replicated with the host's wave clock and transitions, and bot activities keep the player's own; the Flat Water lock described above is gone. The tests and captures are agent-driven evidence. Independent human feedback, physical-controller handling, other GPUs, and live multi-machine play remain unverified.

## Reproduce

```sh
./godot/scripts/validate.sh

# Native GPU height/physics comparison.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-wave-gpu.log \
  --script res://tests/wave_render_test.gd

# Native first person; add record for a PNG sequence at 30 fps.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-first-person.log \
  --script res://tests/playtest_waves.gd -- realtime first-person

# Balanced / full swell, 14 cases. Mode 0 = Accessible, 2 = Simulation.
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-swell-matrix.log \
  --script res://tests/playtest_realism.gd -- swell 1 fast 2
```

The replay scripts suppress profile saves and write evidence under `/tmp/windfall-realism`. Native rendering needs macOS graphics access. Changes are local and uncommitted.
