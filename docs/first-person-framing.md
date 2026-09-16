# First-person visibility — 15 September 2026

The rough-water pass left a visible obstruction during tacks: the crouched
rider's head approached boom height, and the runtime sail shader treated the
viewing area as nearly opaque fabric. This focused follow-up starts at `810147f`.

The first-person camera now sits 30 cm above the posed head centre, with its
existing 10 cm forward offset. The fixed comfort offset avoids an additional
side-switching or zoom animation. Horizontal attachment, the stable horizon,
reduced-motion behavior, and recovery's chase-camera fallback are retained.

The sail shader adds a clear lower panel, bounded in mesh-local metres with a
narrow fabric border. Its 0.16 alpha lets the water and course remain visible
through turns. Upper panels retain their textures and livery; the mast, boom,
and battens remain visible geometry. The same panel appears in chase and
first-person views, on both sides, and across the three art styles. It uses
the existing material and transparency pipeline without a new asset or library.

The implementation follows the installed Godot 4.7 renderer's
[spatial shader alpha contract](https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html).

## Captured comparison

Identical Balanced / Rolling Swell / 11 m/s wind / 8 m/s initial speed tack,
at the same simulation tick. These are native rendered captures.

| Before | After |
| --- | --- |
| ![Boom and opaque sail obscure the view](playtests/first-person-framing/before-tack.png) | ![Water visible through the clear panel](playtests/first-person-framing/after-tack.png) |

[Opposite tack](playtests/first-person-framing/after-opposite-tack.png) and
[chase appearance](playtests/first-person-framing/chase-tack.png).

## Verification

- Full validation: 51 regression scripts and main-scene smoke passed in
  **30.26 seconds**, on Godot 4.7.2 / Apple M3 Pro. The engine emitted its
  macOS system-CA lookup diagnostic; no script or test failures occurred.
- Native GPU readback tests the production sail shader against alternating
  black/white backgrounds in three art styles from both sides. All six checks
  passed: measured background luminance contrast was **0.843** through the
  clear panel and **0.071** through the upper fabric. This test uses an isolated
  flat mesh; gameplay captures additionally check the imported canopy.
- First-person replay: six normal-speed cases in **50.65 seconds**. Chase
  replay: the same six cases in **49.68 seconds**. Both cover both tacks, both
  gybes, a forced recovery, and reversal in Rolling Swell; zero invariant errors,
  six input responses, five maneuver completions, and one recovery followed by
  input response in each run.
- The baseline tack's physical/contact results are exactly equal to the
  revised tack. All six revised cases have identical gameplay/contact results
  between first-person and chase. Camera and material changes do not alter the
  maneuver or recovery logic.

Raw reports: [baseline](playtests/first-person-framing/baseline.json),
[first person](playtests/first-person-framing/first-person.json),
[chase](playtests/first-person-framing/chase.json), and
[verification summary](playtests/first-person-framing/verification.json).

## Reproduce

```sh
./godot/scripts/validate.sh

# GPU check requires native graphics; it is separate from the headless suite.
./go.sh --audio-driver Dummy --log-file /tmp/sail-window.log \
  --script res://tests/sail_window_render_test.gd

# Normal-speed input replay. Use --view=normal for chase.
./go.sh --always-on-top --audio-driver Dummy --log-file /tmp/framing.log \
  --script res://tests/rider_input_trials.gd -- framing realtime --sea=2 \
  --view=first-person --output-dir=/tmp/windfall-framing
```

## Limits

The mast and boom can still cross the forward view during a transfer. The camera
is a comfort viewpoint above the anatomical eye; it does not move the rider.
The rig retains its stylized segmented body and existing animation. Native
replays and inspected stills establish the visibility improvement, not human
camera comfort or lifelike continuous motion. No new water-force tuning was
warranted by this pass. Physical-controller feedback, other GPUs, and live
multiplayer remain unverified. Changes are local and uncommitted.
