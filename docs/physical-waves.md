# Physical waves and board contact — 7 September 2026

This is the historical first wave implementation. The current sea model,
first-person camera, and validation are documented in [Water overhaul](water-overhaul.md).

The board now follows the rendered sea with four-point support, pitch, and
rail-relative heel. Flat Water remains the default comparison condition;
Gentle Chop is available in Settings → Sea condition and persists in the local
profile. No commits, publication, or asset rebuilds are part of this change.

## Ownership and physical contract

- `WaveSurface` owns three analytic traveling waves. World X/Z are metres;
  `height = sum(amplitude * sin(kx*x + kz*z - omega*time))`. The component
  coefficients are `(0.30, 0.10, 1.36, 0.140)`,
  `(0.51, 0.43, 1.96, 0.065)`, and `(-0.35, 0.92, 2.40, 0.025)`:
  wave vector in rad/m, angular frequency in rad/s, amplitude in metres.
  Travel is **along** each wave vector. The dominant swell travels mostly +X,
  matching the default prevailing wind. It turns toward sustained weather with a
  critically damped 60-second time constant (minutes to settle). Gusts do not
  steer it. Forecast updates preserve both direction and angular rate; sampled
  surface velocity includes this slow turning motion. Amplitudes and wavelengths
  remain reproducible rather than simulating a developing wave spectrum.
- `WindField` owns the shared simulation clock and updates the ocean material
  from that clock. Pause freezes it. Resetting a rider samples the current sea
  without resetting everyone else's phase. Two-second Hermite transitions
  preserve height and vertical surface velocity, including interrupted toggles.
  Flat Water reaches exactly zero displacement and velocity. Weather changes
  leave wave phase continuous. Art, quality, and reduced motion affect shading,
  foam, spray, and camera feedback, never wave displacement.
- `BoardContact` samples bow/stern at ±1.35 m and rails at ±0.43 m. Each probe
  contributes bounded upward support from depth and closing velocity along the
  sampled normal. Gravity preload establishes the authored 4.5 cm ride height;
  existing planing adds up to 5.5 cm. It integrates damped pitch and supplies the
  sampled rail slope/rate to `SailingDynamics`, the **sole roll-restoring owner**.
  The old vertical spring is removed, including from recovery.
- `WindSurfer` retains input, CharacterBody collision, yaw, maneuvers, and landing
  policy. The collision body stays level in pitch/roll; physical attitude is
  shown by `RiderPresentation`, keeping horizontal heading calculations stable.
  Brief crest separation does not open a trick opportunity. Intentional jumps,
  rail exits, and sustained separation above 0.5 m can do so. One `water_impact`
  event drives splash, sound, camera impulse, and knee compression from relative
  normal closing speed; scoring stays separate. Reduced motion suppresses camera
  shake and reduces particle effects while preserving physical board motion.

The 350 m water mesh uses a constant 0.625 m grid, approximately ten segments
across the shortest 6.38 m wavelength. The shader samples world coordinates,
not local mesh coordinates, and uses explicit wave time instead of shader TIME.
Decorative foam still uses its own animation clock and does not displace water.

## Measured evidence

Baseline: clean `a3f9783` on `codex/windsurfing-realism`, before edits. Four native
real-time baseline trials and close-up captures established the original
flat-datum board/decorative-wave mismatch. A temporary copy of that commit was
used for isolated handling and performance comparisons.

| Evidence | Result |
| --- | --- |
| Full validation | **47 regression scripts plus main-scene smoke passed in 30.56 s** |
| Deterministic sampler and buoyancy | Exact flat output; finite-difference normal/velocity; transition continuity; five minutes of chop; flat resting error below 0.00001 m |
| Five-minute resting contact test | Maximum centre clearance magnitude 0.0624 m; no growing oscillation |
| GPU geometry readback | 1,944 comparisons, flat/chop, translated mesh, 0/13.75/3,600 s; maximum height error **7.43 mm**, including mesh interpolation and 8-bit readback |
| Engine-tick sailing matrix | **84 × 12 s**, three realism modes × two seas × fourteen wind/maneuver cases; **106.87 s** wall time; **zero airborne ticks** |
| Dedicated runtime checks | Three jumps, each with one impact (~5.02–5.15 m/s); brief impact immersion ~0.16 m; recovery, reset, pause/resume, weather and visual settings checks |
| Authored collision compatibility | 31 rail-riding ticks, clean pop, 177 ramp-collision ticks; movement occurred inside physics ticks |
| Native real-time replays | Revised maneuver replay **50.82 s**; nine contact/camera/style trials **59.73 s**; final focused landing replay **8.58 s** |

Balanced-mode final speed in m/s, with the same scripted input policy:

| Trial | Original flat-datum board | Revised Flat Water | Gentle Chop |
| --- | ---: | ---: | ---: |
| Light reach, 5 m/s wind | 3.213 | 3.213 | 3.212 |
| Beam reach, 11 m/s wind | 11.868 | 11.868 | 11.859 |
| Close-hauled | 3.471 | 3.471 | 3.465 |
| Tack | 9.165 | 9.166 | 9.162 |
| Gybe | 8.622 | 8.622 | 8.617 |
| Strong wind, actively eased | 14.695 | 14.695 | 14.708 |

Flat handling retains the horizontal force model and near-identical speeds.
Vertical recovery is firmer, pitch comes from water rather than decorative trim,
and landings have bounded immersion and compression. Chop adds about 3–5° pitch
in these sailing trials; peak across the matrix was 5.45°. The original and flat
gybe clips a gate pillar, so its speed is not an unobstructed benchmark.
Powered strong-wind trials still overload; eased strong-wind trials stay upright.
Accessible had a late one-tick flat-water tack overload; Simulation had more
strong-wind recovery time. These observations are retained in the raw results.

On Apple M3 Pro / Godot 4.7.1 Compatibility, a fixed Natural Realism/Balanced scene,
fixed camera, disabled vsync, 120 warm-up + 600 measured frames gave:

| Measurement | Original | Revised |
| --- | ---: | ---: |
| Mean rendered frame | 7.12 ms | 8.49 ms |
| Median rendered frame | 6.82 ms | 8.42 ms |
| 95th percentile frame | 9.00 ms | 11.40 ms |
| Draw calls | 475 | 475 |
| Rendered primitives | 128,426 | 703,784 |
| Median player physics tick, separate headless replay | 265 µs | 293 µs |

The final run adds **1.37 ms / 19.2% mean frame time**. Revised runs ranged
from 8.49 to 9.23 ms (roughly **1.4–2.1 ms** over baseline), mainly from the
uniformly denser water mesh. It is a local measurement, not a cross-device
performance guarantee. A moving detail patch could reduce cost later; it is not
needed to own this feature's physical contract.

Raw evidence: [baseline](playtests/physical-waves/baseline.json),
[Balanced flat](playtests/physical-waves/final-mode1-sea0.json),
[Balanced chop](playtests/physical-waves/final-mode1-sea1.json),
[all mode results](playtests/physical-waves/),
[before performance](playtests/physical-waves/perf-before.json),
[after performance](playtests/physical-waves/perf-after.json),
[contact replay](playtests/physical-waves/visual.json).

## Native captures

Baseline and revised beam reach use the same close-up replay camera:

![Baseline decorative ocean](playtests/physical-waves/baseline-beam.png)
![Shared physical chop](playtests/physical-waves/chop-beam.png)

Low side view into the swell, followed by the normal gameplay camera:

![Head seas and board waterline](playtests/physical-waves/head-sea.png)
![Gameplay camera](playtests/physical-waves/gameplay.png)

Landing immersion and recovery:

![Landing contact](playtests/physical-waves/landing.png)
![Recovery on moving water](playtests/physical-waves/recovery.png)

## Run and compare

From the repository root:

```sh
./godot/scripts/validate.sh

# Native, real-time: last argument is 0 Flat Water or 1 Gentle Chop.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-flat.log \
  --script res://tests/playtest_realism.gd -- compare-flat 1 realtime 0
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-chop.log \
  --script res://tests/playtest_realism.gd -- compare-chop 1 realtime 1

# Contact views, jump/recovery, three styles, reduced motion, gameplay camera.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-contact.log \
  --script res://tests/playtest_waves.gd -- realtime

# GPU comparison requires graphics; the main validator is headless.
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-gpu.log \
  --script res://tests/wave_render_test.gd

/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-benchmark.log \
  --script res://tests/benchmark_waves.gd -- 1 benchmark
```

The realism argument `1` selects Balanced (`0` Accessible, `2` Simulation).
Replace `realtime` with `fast` for all fourteen cases; add `--headless` for
numerical results. Outputs go to `/tmp/windfall-realism`. The replay scripts
suppress profile saves. `playtest_waves.gd -- realtime jump` runs one contact case.

## Boundaries

Network host/client participants and server-simulated solo bot activities are
explicitly forced to **Flat Water**, shown in connection status. This covers both
the local controller and snapshot-driven remote riders; leaving the activity
restores the chosen local condition. The server's existing movement/ride-height
model is unchanged. Live multi-machine synchronization was not playtested and
wave-phase replication is outside this increment.

The sea uses gentle swell that slowly aligns with weather, not a weather-generated wave spectrum. It
has no breaking waves, horizontal water-particle orbits, or rigid-body hull
collision. The level CharacterBody preserves existing ramp/rail behavior while
the visible board pitches and heels. Large impacts briefly immerse the board;
this is bounded, not a rigid-body slamming model.

Automated assertions and scripted engine-tick/native rendered playtests are
agent evidence. There is **no independent human feedback** on steering feel or
fun from this change, and no claim of validation on other GPUs or devices.
