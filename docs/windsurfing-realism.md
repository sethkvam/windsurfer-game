# Windsurfing realism review and playtest — 7 September 2026

The board, sail, rider and wind indicators now respond to the same airflow and
clock. Moderate-wind reaches and tacks are steadier, easing unloads the rig, and
strong wind still demands appropriate trim.

## Baseline and priorities

Reviewed the clean `7797294` native Godot implementation, launched Freeride,
tried trim/steering inputs, and inspected rendered close-ups. The original 44
regression scripts plus main-scene smoke passed in **17.6 seconds**.

The largest gaps were favorable lift even on the wrong sail face, sideways
planing, roll/weight-shift signs, divergent player/streak clocks after menus,
session-age-dependent gust frequency during weather changes, a board hovering
half a metre above the waterline, and a nose-facing sail with overlong rider arms.

## Changes

- **Wind:** one runtime clock for player and streaks; continuous integrated gust
  phase through weather updates; no invented gust activity in gustless weather.
  Difficulty settings share the same sampled physical wind.
- **Sail:** signed incidence can produce backed-sail braking. Assistance targets
  attached flow relative to apparent wind and yields while W/S is held. Camber
  follows force magnitude and loaded face; a feathered sail loses pressure but
  can luff, while calm airflow stops flutter.
- **Board:** forward-only planing, fin-induced drag while planing, corrected roll
  and recovery-impulse signs, prompt release from the heel limit, and a buoyancy
  spring that rests near the waterline and rises 5.5 cm onto the plane.
- **Windsock:** follows apparent wind at the moving masthead, matching the sail.
  World streaks and the cyan compass arrow retain true wind. The HUD sail
  diagram trails aft, and its apparent-wind arrow remains visible while coasting
  in calm true wind. Angle interpolation
  also removes near-parallel vector-rotation errors in changing winds.
- **Rider/assets:** rebuilt the Blender source and GLB with an aft-facing sail,
  lower boom, shorter arms, shared canopy subdivisions, and joint/grip anchors.
  The torso shifts with load and steering, knees and elbows bend. The later
  [rider animation pass](rider-animation.md) adds supported steps, explicit
  release/regrip transfers and recovery handholds without stretching limbs.
  Removed the fabric's inverted-hull outline, which obscured its back face.

Existing WindField, SailingDynamics, WindSurfer and RiderPresentation ownership
remains in place. The board asset and gameplay controls retain their existing
roles; Blender remains an authoring dependency only.

## Verified playtesting

The repeatable main-scene driver runs inside actual **engine physics ticks**,
using Input actions, the real player, collision bodies, wind field, rig and camera.
It covers 14 twelve-second trials per realism mode: calm, 5/11/18 m/s reaches,
close/broad reaches, dead up/downwind, both tacks, tack/gybe transfers, strengthening
and veering gusts, active easing in strong wind, and wind dying away. All three
modes were exercised: **42 trials / 8 minutes 24 seconds of simulated sailing**.

The four key Balanced trials were also rendered at normal speed for 48 simulated
seconds (**51.0 seconds wall time**). The final complete rendered matrix took
**21.7 seconds**. The final **45 regression scripts plus main-scene smoke** passed
in **16.5 seconds**. Blender's final rebuild took **1.5 seconds**.

Selected Balanced results, using identical input policies and collision-free
comparison runs (speed is m/s at twelve seconds):

| Trial | Before | After | Observed change |
| --- | ---: | ---: | --- |
| 11 m/s beam reach | 8.0 | 11.9 | Peak heel 31° → 9.8°; no revised wipeout |
| Close-hauled | 1.1 | 3.5 | Peak heel 31° → 9.4°; no revised wipeout |
| Tack | 1.9 | 9.2 | Completed transfer; rebuilt speed without a wipeout |
| 5 m/s light reach | 4.1 | 3.2 | Displacement sailing; remains below planing speed |

Additional observations: calm produces no motion or streaks; upwind runs drift
without useful forward sail drive; dying wind reduces speed and planing; tacks
and gybes complete in all three modes. The 18 m/s eased trial stays upright in
all modes, while unattended powered strong-wind runs can still overload. The
revised gybe replay briefly contacts a gate pillar (four ticks); its speed is not
used as an unobstructed benchmark.

Regression assertions additionally cover passive energy loss, backwind lift
reversal, sideways/reverse planing rejection, hour-old weather transitions,
shared clock after activity selection, actual mesh contact positions, and sail/
windsock calm behavior. Measured forearm length variation stayed below 0.001% in
the revised trial matrix.

Raw results: [baseline](playtests/windsurfing-realism/baseline.json),
[Balanced](playtests/windsurfing-realism/final.json),
[Accessible](playtests/windsurfing-realism/accessible.json),
[Simulation](playtests/windsurfing-realism/simulation.json),
[normal-speed replay](playtests/windsurfing-realism/live.json).
Earlier accelerated exploratory sweeps are excluded from movement evidence:
they called movement outside physics ticks and inflated travel distances.

## Native captures

Original rig close-up (before implementation; different camera angle):

![Original forward sail and high waterline](playtests/windsurfing-realism/baseline-rig.png)

Revised rig under load, captured from the final physics-tick replay:

![Revised sail, planted rider and apparent-wind sock](playtests/windsurfing-realism/final-beam_reach-299.png)

After the tack transfer:

![Revised rig on the opposite tack](playtests/windsurfing-realism/final-tack-299.png)

## Reproduce

```sh
./godot/scripts/validate.sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --path godot \
  --audio-driver Dummy --log-file /tmp/windfall-replay.log \
  --script res://tests/playtest_realism.gd -- replay 1 realtime
```

Omit `realtime` for the full 14-trial matrix. Use mode `0`, `1`, or `2` for
Accessible, Balanced, or Simulation. Add `--headless` for numerical results only.
The test driver writes JSON and optional PNG captures to `/tmp/windfall-realism`.
The 10× replay uses 600 engine ticks/sec, preserving a 1/60-second simulation step.

## Remaining limits

These are agent-driven playtests, not independent human assessments of enjoyment.
The follow-up [physical waves implementation](physical-waves.md) replaces the
flat datum with shared sampled/rendered water, four-point support, pitch and
relative-surface impacts, while retaining an explicit Flat Water comparison. The sail is an empirical force model and
shader-deformed fabric, and the procedural fallback rider has simpler gestures.
Maneuvers keep feet planted rather than animating full footwork around the mast.
Boost and freestyle retain their existing game assistance. Live multiplayer,
gamepad hardware and other operating systems were not playtested in this pass.
