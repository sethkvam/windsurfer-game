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

The library includes 24 scenarios:

| Group | Motions |
| --- | --- |
| Sailing | Easy reach, powered planing, chop absorption, pumping |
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

A second readout line shows the physics the pose feeds: **rig roll** is the
rig-contact roll moment gameplay computes from this stance (with the peak since
tick 0), and **sail gap** is the body envelope's distance to the sail, mast and
booms (with the minimum). Both come from the same `RigBodyContact` geometry
gameplay uses. The staged sail angle is fixed, so treat them as a comparison
between lanes and tacks, not as gameplay values.

**Port tack / Starboard tack** stages every motion without its own direction
(sailing, air tricks, rails, cancelled tack) with the sail to port (+X) or
starboard (−X). Tacks, gybes and wipeouts already exist in both directions.
Trick poses are authored on port tack. On starboard the stance mirrors them
across the board's centreline: left and right limbs swap, and lateral offsets,
yaw and roll change sign, so a lean into the rig stays a lean into the rig.
Every edit therefore shows on both tacks; check both before adopting a pose.

**Ghost** draws the reference rider and rig translucently inside the working
copy view, so small differences show in one picture. **Trails** draws the
hand and foot paths over the whole motion (the reference's too, dimmer, while
Ghost is on).

## Edit and compare

The reference begins with the game's tuning at launch. Controls affect only
the working copy until **Use copy as reference** is pressed. **Reset copy to
reference** discards the current edits. Camera, clip and rig changes preserve
the tuning in each lane.

- Trick controls adjust torso response, arm/leg expression and body offsets.
  Each named trick also has additive XYZ rotations for the body and four limbs.
- **Hand and foot targets.** While a trick pose shows, coloured handles mark
  the working copy's hands and feet. Drag one to where it should go; the drag
  moves in the view plane, so use Side/Front/Top to place depth. The limb then
  bends at the elbow/knee to reach the point and ignores its angle offsets.
  **Pin** holds an end point where it is now; the X/Y/Z fields (board space in
  metres: X starboard, Y up, Z aft) nudge it; **Clear** returns to angles. A
  target the limb cannot reach leaves it at full stretch toward it. Targets
  are stored per pose in board space, so a hand on the mast stays there
  through spins. They are stored as port-tack positions: on starboard a
  handle sits on the mirrored limb (the left-hand handle on the right hand)
  and the X/Y/Z fields still show the port value. Trails follow the physical
  hands and feet, so their colours swap limbs on starboard. The procedural fallback rig aims its rigid limb instead.
- **Entry and release.** Each trick pose can shape how the torso and limbs
  move into it (**Shape entry**) and out of it (**Shape release**): a time
  (0.04–1 s), one of Godot's Tween curves (Linear, Sine, Cubic, Back, …) and an
  easing (In, Out, In-out, Out-in). A sketch under the controls shows the
  curve. Leaving a pose uses its release; otherwise the next pose's entry
  applies. With both off the torso follows **Torso response** and the limbs
  ease over 0.22 s, as before. Gameplay still decides when a pose starts and
  ends: a grab's pose lasts while the grab is held, so letting go plays its
  release in the air. The grab clips let go two ticks before touchdown, where
  `trick_trial`'s staged input does
  ([05](../.scratch/animation-lab/issues/05-lab-grab-release-timing.md)). At
  touchdown the torso carries on from its in-flight pose into the sailing
  stance ([06](../.scratch/animation-lab/issues/06-jump-takeoff-landing-torso.md)).
- Spins and flips share the **Airborne** pose; all rail balances share **Grind**.
- Sailing/transfer controls adjust step duration and lift. These are shared
  across common motions and become visible when the solver requests a step.
- Recovery controls adjust catapult arc, swim cadence and recovery response.
  Recovery phase durations continue to come from the game's `RiderSim` constants.

The production resource keeps every global default. It adds one adopted pose:
in the **Sail Grab**, the left hand leaves the boom and reaches up to the
mast/luff while the torso leans into the rig (`body` Z −15°, `left_arm`
X 90° / Z −70°). Since 2026-10-05 the Sail Grab also has a shaped entry
(0.18 s, Cubic Out: a decisive reach that settles) and release (0.12 s, Quad
Out); see [02](../.scratch/animation-lab/issues/02-phase-transition-controls.md).
The **Airborne** pose has a 0.35 s Sine In-out entry, so a jump eases out of
the sailing hang instead of leaving it at full speed
([06](../.scratch/animation-lab/issues/06-jump-takeoff-landing-torso.md)).
Building or running the lab never changes the resource;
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

**Play in game** runs the selected trick in the real game, rendered, with the
working copy on the selected tack and the current realism mode. It saves the
working copy to `user://animation-lab-play-in-game/` and starts
`res://tests/trick_trial.gd`, which drives the trick through `RiderIntent`
(staged steady wind, flat sea, close camera). When the run ends the status line
shows PASS/FAIL, the landed label and the peak rig roll; the folder keeps the
report and entry/hold/release/landing/sailing frames. It covers the jump,
180/360 spins, both loops and the three grabs. The 720 and Storm Orbit need more
airtime or flow than the staged jump gives. From a terminal:

```bash
./go.sh --headless --script res://tests/trick_trial.gd -- --trick=spin_360 \
  --tack=starboard --profile=/path/draft.tres     # default: sail_grab, all modes, both tacks
```

**Play freely** opens the normal game with the working copy, so you can try any
motion with your own keyboard or controller: pick an activity, sail, jump and
hold tricks as usual. It saves the same `working-copy.tres` and launches the
game with `-- --animation-profile=<path>`. Only that launch's local rider uses
the draft; the window title and a gold **DRAFT ANIMATION** label at the top of
the screen name it. Nothing else changes: the runtime profile
(`player/rider_animation_defaults.tres`) and your saved drafts stay as they
are, and a normal `./go.sh` launch uses the runtime profile. From a terminal:

```bash
./go.sh -- --animation-profile=/path/draft.tres
```

## Captures, filmstrips and variant grids

All three render offscreen and read their own viewports, so they finish even
when the lab window is hidden or not presenting. Each writes a PNG, the
working-copy `.tres`, the reference `-reference.tres` and a JSON with the clip,
tick, tack, rig, art style, camera and physics readouts. Keep them together.

- **Capture…** — reference and working copy at this frame and camera.
- **Filmstrip…** — reference vs working copy at every phase midpoint from the
  Side, Front and Close cameras.
- **Variant grid…** — choose several `.tres` files; they render beside the
  reference and working copy at this frame from the current and Close cameras.
  The PNG lands next to the first file.
- **Open capture…** — choose any of those JSON files to restore its motion,
  frame, tack, rig, art style, camera, reference and working copy.

The same renderer runs from a terminal (needs a display, not `--headless`):

```bash
./go.sh --script res://tools/animation_lab/lab_sheet.gd -- --clip=sail_grab \
  --profile=draft.tres [--reference=original.tres] [--tack=starboard] \
  [--variants=a.tres,b.tres] [--ticks=90] [--views=Side,Front,Close] \
  [--rig=fallback] --out=/tmp/sail-grab.png
```

Without `--ticks` it uses every phase midpoint; the reference defaults to the
runtime profile. With one tick, profiles become columns.

## Evidence and limits

The lab supplies deterministic gameplay facts at 60 Hz; it does not simulate
player input, flight physics, scoring or rail acquisition. The jump height is
a staged inspection arc. Spins use the controller's rotation rates; recovery
uses its existing phase durations. The contact solver remains active. This is
a pose/parameter editor with per-pose entry/release curves, not a keyframe
editor or a physics playtest.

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
- The Sail Grab gameplay trial (now `trick_trial.gd`) passed **6/6 cases in 2.1 s** (three realism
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
  --script res://tests/run_tests.gd -- animation_lab_test

# Native screenshots, both tuning resources and JSON replay details.
./go.sh --audio-driver Dummy --log-file /tmp/animation-lab-capture.log \
  --script res://tests/capture_animation_lab.gd -- /tmp/animation-lab

# Actual trick gameplay through RiderIntent (Sail Grab: all modes, both tacks).
./go.sh --headless --script res://tests/trick_trial.gd

# Complete gameplay regression suite.
./godot/scripts/validate.sh
```

Implementation uses Godot's built-in
[SubViewportContainer](https://docs.godotengine.org/en/stable/classes/class_subviewportcontainer.html)
and [ResourceSaver](https://docs.godotengine.org/en/stable/classes/class_resourcesaver.html);
it adds no runtime package dependencies. Scenarios live in
`godot/tools/animation_lab/catalog.gd`; shared parameters live in
`godot/player/rider_animation_tuning.gd`.
