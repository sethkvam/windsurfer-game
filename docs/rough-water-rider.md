# Rough-water board contact and rider motion — 15 September 2026

The subsequent [first-person visibility pass](first-person-framing.md) addresses
the sail/boom obstruction documented below.

This pass joins the existing physical sea and supported rider animation. It
starts from local `main` at `d729494`. The implementation uses the existing
Blender-authored rig and its contact anchors; no asset rebuild is required.

## Behavior

- Turning bow, stern and rail probes now use their own angular and linear
  velocity when calculating water support and the changing surface slope.
  Pitch and roll target rates include the derivative of the angle, rather than
  treating height differences as angles. Six translating/rotating finite
  difference cases failed both rate checks before this correction and pass now.
- The rider flexes into upward wave support and counterbalances board pitch.
  Hand transfers take priority over that extra body motion. Longer steps around
  the mast take longer than small stance changes; gameplay input and maneuver
  completion retain their existing timing.
- The stance solver leaves room for folded knees and elbows and gives planted
  boots the final reach correction when a lifted foot and preferred crouch
  compete. Limb lengths remain fixed.
- During recovery the visible board continues to follow physical pitch. Phase
  transitions capture the actual posed contacts in board space. Released hands
  approach torso clearance gradually, and free wrists move at a bounded rate
  relative to the tumbling shoulder. Joint bend directions rotate with the limb
  instead of flipping across a folded-arm singularity. During recovery, the
  solver chooses the valid elbow/knee position closest to its previous position
  relative to the board, accounting for the moving torso. Contact blending remains
  active for at least half a second after climbing and until both hands have
  regripped. The smaller climbing-foot arc leaves room for the knees under the
  torso; hand pickup waits until the glove is within 1.5 cm of its destination.

`WindSurfer` owns input, forces, maneuvers and recovery timing. `BoardContact`
owns heave and pitch; `SailingDynamics` remains the sole roll-restoring owner.
`RiderPresentation` reads physical facts and changes only the visible pose.
Flat Water remains an exact comparison condition. Network participants and
server-simulated bot activities retain the existing flat-water restriction.

## Verification

The expanded input driver checks real engine physics ticks across three realism
modes, 5/11/18 m/s wind, 1/8 m/s initial speed, and eight sailing/maneuver/recovery
scenarios. Sea state is applied after profile initialization and checked against
the actual wave gain, so saved/default settings cannot silently override it.
It measures visible
mesh endpoints and imported boom anchors. Each case checks supported-foot drift
and gripping-hand error against 3 mm, and limb travel against 20 cm per 60 Hz
physics tick. Forced wipeouts are labeled; stalled maneuvers remain in the data.

The contact regression also keeps the water moving throughout maneuvers,
reversals, recovery and respawn, including roughly 14-degree board pitch.
The existing clearance regression checks imported sail, mast and torso triangles.
Numerical matrices run at 2,400 engine physics ticks per wall-clock second with
40× time scale, preserving 1/60 simulated second per tick. Rendered accelerated
trials use 600 ticks/10×; `realtime` uses 60 ticks/1×.

### Measured results

All 432 cases passed with zero invariant errors. Each sea batch took about
29.1 seconds. Maximum errors below are measured from the visible rig; limb
travel is a continuity bound, not a claim of lifelike motion.

| Sea | Cases | Supported-foot drift | Gripping-hand error | Limb travel per tick | Maximum board pitch |
| --- | ---: | ---: | ---: | ---: | ---: |
| [Flat](playtests/rough-water-rider/sea-0.json) | 144 | 0.064 mm | 2.944 mm | 19.67 cm | 0° |
| [Chop](playtests/rough-water-rider/sea-1.json) | 144 | 0.063 mm | 2.992 mm | 19.60 cm | 3.43° |
| [Swell](playtests/rough-water-rider/sea-2.json) | 144 | 0.063 mm | 2.968 mm | 19.15 cm | 14.90° |

All 432 cases responded to input, including all 93 cases that recovered from a
wipeout. The matrix retains low-speed stalls and reaches, so maneuver completion
is not expected in every case. The full regression suite passed all 51 scripts
and the main-scene smoke test in 30.44 seconds
([log](playtests/rough-water-rider/validation.txt)). The clearance test passed
14,448 hand-frame checks with zero intersections.

### Native captures

Close and chase replays each passed six swell scenarios: both tacks, both gybes,
forced recovery and a reversal. These used accelerated rendering. The chase run
took 8.67 seconds; the close run took 203.30 seconds because the background
window paused rendering, so its wall time is not a performance benchmark.
The captures show planted feet through the tack and a pitched board under the
climbing rider. Extreme rig swings can still leave hands released, and recovery
retains the stylized segmented appearance of the existing asset.

| View | Before | After |
| --- | --- | --- |
| Tack | ![Before tack](playtests/rough-water-rider/before-tack.png) | ![After tack](playtests/rough-water-rider/after-tack.png) |
| Recovery | ![Before recovery](playtests/rough-water-rider/before-recovery.png) | ![After recovery](playtests/rough-water-rider/after-recovery.png) |

The before images and [rider-before report](playtests/rough-water-rider/rider-before.json)
already include the probe-rate correction, isolating presentation changes.
The [original swell baseline](playtests/rough-water-rider/baseline-swell.json)
predates both changes. Final rendered reports:
[close](playtests/rough-water-rider/close.json),
[chase](playtests/rough-water-rider/chase.json),
[first-person](playtests/rough-water-rider/first-person.json).

The first-person run used normal time (60 Hz/1×) and passed six cases in
50.26 seconds, including input response after recovery. The recovery camera
pulls out to show the climb. Screenshot inspection also shows substantial
sail/boom occlusion during the tack; first-person framing still needs a separate
polish pass. These are scripted native replays and inspected stills, not an
independent human assessment of continuous animation or camera comfort.

![Gameplay chase view during tack](playtests/rough-water-rider/chase-tack.png)

![First-person tack and rig occlusion](playtests/rough-water-rider/first-person-tack.png)

![Recovery camera with first-person selected](playtests/rough-water-rider/first-person-recovery.png)

## Reproduce

```sh
./godot/scripts/validate.sh

# 144 input cases in full swell. Use --sea=0 for flat, --sea=1 for chop.
./go.sh --headless --audio-driver Dummy --log-file /tmp/rider-swell.log \
  --script res://tests/rider_input_trials.gd -- swell fast --sea=2 \
  --output-dir=/tmp/rider-swell

# Six native, normal-time cases: both tacks, both gybes, forced recovery, reversal.
# Other views: normal (gameplay chase), first-person.
./go.sh --always-on-top --audio-driver Dummy --log-file /tmp/rider-close.log \
  --script res://tests/rider_input_trials.gd -- close realtime --sea=2 \
  --view=close --output-dir=/tmp/rider-close

# Reproduce one case: realism, wind m/s, initial speed m/s, scenario.
./go.sh --headless --audio-driver Dummy --log-file /tmp/rider-case.log \
  --script res://tests/rider_input_trials.gd -- case fast --sea=2 \
  --case=2,18,8,easing --output-dir=/tmp/rider-case
```

Evidence is agent-driven. Human handling/fun feedback, physical controllers,
other GPUs, multiplayer waves and shader-deformed sail clearance are outside
this pass. The rider remains a stylized segmented rig; these changes do not add
finger articulation or a deformable torso.
