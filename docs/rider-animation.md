# Rider animation — 7 September 2026

For the subsequent rough-water contact, stepping and recovery improvements, see
[Rough-water board contact and rider motion](rough-water-rider.md).

The Blender rider and native Godot presentation now use staggered boots, supported steps, sequential boom transfers, and deck handholds during recovery. `RiderPresentation` owns all contact and pose timing; `WindSurfer` retains control, sailing forces, maneuver decisions, and recovery duration.

## What changed and why

The rendered baseline showed parallel feet remaining fixed through turns, hands interpolating across the rig, and a loose recovery pose followed by a reset. The updated asset has visible soles and ankle anchors, with matched arm and leg lengths. The generator, `.blend`, GLB and manifest are integrated; the hero contains 12,462 triangles and retains the original board geometry.

- Supporting feet stay in board-local coordinates. One foot lifts, travels and replants over 0.28 seconds while hips and bent knees accommodate the contacts. Tacks bring the feet forward around the mast; gybes keep the aft stance until the sail changes side.
- A boom transfer releases one hand, reaches around the mast, then regrips the actual opposite-rail anchor before transferring the other hand. Arrival controls the visual sequence. A sudden rig swing beyond physical arm reach releases contact until the hand can reach again; a wide cancelled swing adds a forward step so the transfer can finish. Torso clearance redirects free reaches.
- Catapult starts from the actual entry pose. Treading approaches the board, climbing uses deck holds, and staggered planting precedes sequential boom pickup. Returning to sailing blends from the final climb pose. Existing recovery duration and input processing are unchanged.
- Two-bone posing preserves segment lengths and transports bend direction between frames. Respawn clears stale contacts. The existing freestyle and procedural fallback paths remain available.

The implementation uses existing anchors and posing helpers; Blender is an authoring dependency only. Preexisting physical-wave changes were preserved.

## Evidence and scope

[Before video](playtests/rider-motion/before.mp4) and [after video](playtests/rider-motion/after-final.mp4) replay identical supplied presentation states at 60 fps, with 24 seconds at the normal camera followed by the same 24 seconds close up. They include both tacks, both gybes, complete recovery and a reversed tack. These are native rendered pose comparisons, not physics-driven input evidence. The baseline was captured before editing the rig.

[Input-driven video](playtests/rider-motion/live-final.mp4) records real Godot Input actions and authoritative sailing/recovery state at normal speed. It repeats both tacks, both gybes and an interrupted turn in normal and close views. The interruption deliberately injects a wipeout and is labeled as forced in the [final input JSON](playtests/rider-motion/input-live-final.json). The subset completed in **76.1 seconds** with 8 completed maneuvers and 2 complete recoveries, both followed by input response.

[Final matrix](playtests/rider-motion/input-final.json) covers 144 eight-second trials: all three realism modes, 5/11/18 m/s wind, initial speeds 1/8 m/s, reaches, both tacks, both gybes, interruption, reversal and easing. The rendered matrix runs accelerated physics; screenshots retain actual scenario names and parameters. Slow/stalled trials are retained even when they do not complete a maneuver. A completion is recorded only from the gameplay event. The final matrix finished in **134.9 seconds**: 144/144 input-response cases, 72 maneuver-completion cases (31 ending port, 41 starboard), and 30 recoveries with resumed input; no invariant failures. A [post-fix headless rerun](playtests/rider-motion/input-final-contact.json) repeated all 144 cases in **115.5 seconds**, with identical completion/recovery counts and no invariant failures. The Blender rebuild took **6.1 seconds**.

The complete validation suite passed: 49 regression scripts plus the main-scene runtime smoke in **32.0 seconds**. A subsequent focused check also confirmed both hands regrip after the wide-angle transfer. Contact tests measure visible mesh endpoints rather than relying only on target metadata. Supported-foot drift was at most 0.034 mm, gripping-hand error 0.017 mm, segment-length error 0.004 mm, and the largest sampled single-frame limb movement 0.174 m. A separate clearance sweep checked 14,448 hand frames across 24 loaded/unloaded, both-direction tack/gybe sweeps with zero intersections against imported sail, mast and torso triangles. See [validation output](playtests/rider-motion/validation.log).

## Visual assessment and limitations

The forward tack steps and aft gybe stance are distinct in close-up; the normal camera mainly communicates the crouch, weight shift and rig transfer. Visible boots make planting easier to read. Recovery now approaches and holds the board, though the low climbing pose is partly hidden by the deck and water. The stylized rigid torso, simple glove shapes and long reaches still look procedural, especially at extreme sail angles. Hands have no finger articulation. The procedural fallback intentionally keeps its simpler existing rig and does not have the authored boots or joint contacts. The authored freestyle replay completed in **32.1 seconds**; see the [grab pose](playtests/rider-motion/freestyle-close-1380.png). The fallback turn/recovery/grab replay completed in **31.6 seconds**; see the [fallback close-up](playtests/rider-motion/fallback-close-0090.png).

The clearance test covers imported geometry and the exercised trajectories; it does not prove clearance from shader-deformed sail fabric or every possible collision pose. The input matrix uses flat water and unobstructed trial positions. Existing wave regression tests pass, but this is not an exhaustive rough-water rider visual assessment. Native renders and automated input trials were inspected by the agent; independent human playtesting and hardware-controller feedback remain outstanding.

## Reproduce from the repository root

```bash
# Rebuild authored source and runtime asset, then import.
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python tools/blender/build_windsurfer_hero.py
./go.sh --headless --editor --import --log-file /tmp/rider-import.log

# Full regression suite.
./godot/scripts/validate.sh

# Identical 48-second normal/close pose comparison timeline.
./go.sh --audio-driver Dummy --fixed-fps 60 --write-movie /tmp/rider-after.avi --log-file /tmp/rider-after.log --script res://tests/playtest_rider_motion.gd -- after

# Normal-speed, actual-input 80-second normal/close subset.
./go.sh --audio-driver Dummy --fixed-fps 60 --write-movie /tmp/rider-live.avi --log-file /tmp/rider-live.log --script res://tests/rider_input_trials.gd -- live realtime

# Rendered 144-case matrix; add --headless for a nonvisual rerun.
./go.sh --audio-driver Dummy --log-file /tmp/rider-matrix.log --script res://tests/rider_input_trials.gd -- final

# Fallback and freestyle pose regression captures.
./go.sh --audio-driver Dummy --fixed-fps 60 --log-file /tmp/rider-fallback.log --script res://tests/playtest_rider_motion.gd -- fallback fallback
./go.sh --audio-driver Dummy --fixed-fps 60 --log-file /tmp/rider-freestyle.log --script res://tests/playtest_rider_motion.gd -- freestyle tricks
```

The scripts write PNGs and JSON under `docs/playtests/rider-motion`. Godot writes AVI for movie capture. The retained MP4 files are transcodes of those recordings. The before movie is retained evidence of the starting dirty worktree; running the current script renders the updated asset and presentation.
