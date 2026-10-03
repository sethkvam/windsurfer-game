# Animation Lab

Run `./animation-lab.sh` from the repository root, or open
`godot/tools/animation_lab/animation_lab.tscn` in Godot and run that scene.
This native tool uses Windfall's actual authored rider, `RiderStance`, contact
solver and `RiderPresentation`. It is inspired by the
[animation editor reference](https://x.com/trq212/status/2105849295580889208).

For continued development, see the [workstream handoff](animation-lab-handoff.md)
and [next-agent initialization prompt](animation-lab-next-agent-prompt.md).

On a fresh checkout, import the project first:

```bash
./go.sh --headless --editor --import --quit
./animation-lab.sh
```

![Edited pose beside its reference](playtests/animation-lab/edited-comparison.png)

## Inspect a motion

The library includes 23 scenarios:

| Group | Motions |
| --- | --- |
| Sailing | Easy reach, powered planing, chop absorption |
| Transfers | Both tacks, both gybes, cancelled tack |
| Air and tricks | Jump/landing, 180/360/720 spins, forward/backward loops, Sail Grab, Fin Reach, Rig Transfer, Storm Orbit |
| Rails | Centered carve, nose balance, tail balance |
| Recovery | Port and starboard wipeout, through catapult, tread, climb and regrip |

Choose a motion, then use the phase buttons or scrubber to inspect a moment.
Space plays/pauses, left/right arrows step one frame, and Home restarts. Text
and numeric fields keep their normal typing controls. Playback ranges from
0.1× to 2× and can loop or stop on the final frame.

Orbit, Side, Front, Top and Close cameras are synchronized between the views.
Drag a view to orbit and scroll to zoom. **Track rig** keeps jumps and loops centered;
turn it off to inspect motion against a fixed camera. **Compare** gives the
working copy the full viewing area when disabled. Both rig implementations and
all three existing art styles are available.

Full sail loops use an open studio so the inspection floor cannot hide the
inverted rig. Other motions retain the grid for spatial reference.

The green timeline curve shows the supplied board height. Foot/hand support
readouts come from the actual solved stance. During tricks, the readout shows
accumulated pitch/spin and board height instead of stale contact counts.

## Edit and compare

The reference begins with the game's tuning at launch. Controls affect only
the working copy until **Use copy as reference** is pressed. **Reset copy to
reference** discards the current edits. Camera, clip and rig changes preserve
the tuning in each lane.

- Trick controls adjust torso response, arm/leg expression and body offsets.
  Each named trick also has additive XYZ rotations for the body and four limbs.
- Spins and flips share the **Airborne** pose; all rail balances share **Grind**.
- Sailing/transfer controls adjust step duration and lift. These are shared
  across common motions and become visible when the solver requests a step.
- Recovery controls adjust catapult arc, swim cadence and recovery response.
  Recovery phase durations continue to come from the game's `RiderSim` constants.

The production resource keeps every global default. It adds one adopted pose:
in the **Sail Grab**, the left hand leaves the boom and reaches up to the
mast/luff while the torso leans into the rig (`body` Z −15°, `left_arm`
X 90° / Z −70°). Building or running the lab never changes the resource;
only an explicit export does. Details and evidence are in the
[handoff](animation-lab-handoff.md#adopted-sail-grab).

![Original Sail Grab (top) and adopted pose (bottom), launch to settle](playtests/animation-lab/sail-grab/sail-grab-sequence-back.png)

## Keep a draft or bring it into gameplay

**Save draft** writes `user://animation-lab-draft.tres`; the status line shows its
absolute path. **Load…** restores a saved tuning resource into the working copy.
**Export…** lets you choose a `.tres` destination, including a project-local file
if the current environment restricts the user-data directory. Save before closing;
drafts are not automatically saved or loaded.

To adopt a reviewed draft, export it to
`godot/player/rider_animation_defaults.tres`, inspect the Git diff, then restart
the game. That file is the shared resource the runtime stance loads. Re-run
`./godot/scripts/validate.sh` and inspect the relevant motions in actual gameplay:
stance tuning participates in body/rig contact and support, so an attractive
isolated pose is not evidence of safe sailing behavior.

For Sail Grab drafts, `res://tests/sail_grab_trial.gd` plays the real trick
through `RiderIntent` in all three realism modes on both tacks. Pass
`--profile=<draft.tres>` to try a draft without exporting it, and
`--view=normal|close --output-dir=<dir>` (without `--headless`) for rendered
entry/hold/release/landing/sailing frames.

**Capture…** writes a PNG, working-copy `.tres`, reference `-reference.tres` and
JSON with the clip, frame, rig, art style and camera. Keep these files together.
To reproduce a capture, load its tuning resource, choose the JSON's clip and
frame, and use the recorded camera settings. Reference tuning can be restored
by loading its resource and pressing **Use copy as reference**, then loading
the working-copy resource.

## Evidence and limits

The lab supplies deterministic gameplay facts at 60 Hz; it does not simulate
player input, flight physics, scoring or rail acquisition. The jump height is
a staged inspection arc. Spins use the controller's rotation rates; recovery
uses its existing phase durations. The contact solver remains active. This is
a pose/parameter editor, not a keyframe-curve editor or a physics playtest.

Backward seeks reset the stance, contacts, joint history and wind cue, then
replay from a settled initial state. Meshes and shaders are reused. Sail and
windsock shader time follows the playhead; gameplay continues to use wall time.

Verified with the adopted Sail Grab profile on Godot **4.7.2**, macOS,
OpenGL Compatibility / Apple M3 Pro (2026-10-02):

- Focused lab checks passed in **10.0 s**: all 23 motions with authored and
  fallback rigs; forward, backward and direct seeks; fresh/reused rig equality;
  isolated edits; save/load; reference promotion; looping and frame stepping.
  The checks compare against the loaded profile, not an assumed empty one.
- The native render sweep captured **27 frames in 5.5 s**.
- The Sail Grab gameplay trial passed **6/6 cases in 2.1 s** (three realism
  modes × both tacks). Rendered normal and close camera runs passed at 22.4 s each.
- All 59 regression scripts, the six-case rolling-swell input replay and the
  main-scene smoke passed. The sandbox interrupted the wrapper, so this was a
  split run with no single suite time; see the handoff.
- An exact transform comparison found that only the Sail Grab motion changed.

These are agent-operated rendered and automated checks. They do not establish
independent human animation-quality approval or controller feel. The
`edited-comparison` example below uses deliberately exaggerated draft angles;
those values are not the runtime defaults.

Selected captures: [pose comparison](playtests/animation-lab/edited-comparison.png),
[fallback comparison](playtests/animation-lab/fallback-comparison.png),
[720 spin](playtests/animation-lab/spin_720.png),
[Storm Orbit](playtests/animation-lab/storm_orbit.png),
[recovery](playtests/animation-lab/recovery_port.png).
Sail Grab adoption: [lab bundle](playtests/animation-lab/sail-grab/sail-grab-authored-hold.png),
gameplay hold [before](playtests/animation-lab/sail-grab/gameplay-port-close-hold-original.png)
and [after](playtests/animation-lab/sail-grab/gameplay-port-close-hold-adopted.png),
plus the rest of [`sail-grab/`](playtests/animation-lab/sail-grab/).

Logs from the lab implementation session (original profile):
[game regression suite](playtests/animation-lab/validation.txt),
[focused lab checks](playtests/animation-lab/lab-checks.txt),
[native capture sweep](playtests/animation-lab/render-checks.txt).

```bash
# Deterministic replay, editor lifecycle and resource round-trip checks.
./go.sh --headless --log-file /tmp/animation-lab-test.log \
  --script res://tests/animation_lab_test.gd

# Native screenshots, both tuning resources and JSON replay details.
./go.sh --audio-driver Dummy --log-file /tmp/animation-lab-capture.log \
  --script res://tests/capture_animation_lab.gd -- /tmp/animation-lab

# Actual Sail Grab gameplay through RiderIntent (all modes, both tacks).
./go.sh --headless --script res://tests/sail_grab_trial.gd

# Complete gameplay regression suite.
./godot/scripts/validate.sh
```

Implementation uses Godot's built-in
[SubViewportContainer](https://docs.godotengine.org/en/stable/classes/class_subviewportcontainer.html)
and [ResourceSaver](https://docs.godotengine.org/en/stable/classes/class_resourcesaver.html);
it adds no runtime package dependencies. Scenarios live in
`godot/tools/animation_lab/catalog.gd`; shared parameters live in
`godot/player/rider_animation_tuning.gd`.
