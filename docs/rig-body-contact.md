# Rig/body contact — 16 September 2026

The rider now takes supported steps around the front of the mast before the rig
changes sides. A swept contact solve prevents the accepted boom, mast and sail
proxy from crossing the torso/head. A stopped swing loads the stance and board
roll; excess load enters the existing authoritative fall/recovery sequence.

## Ownership and behavior

- `WindSurfer` owns `RigBodyContact`, adopts its accepted rig angle before the
  sailing force step, and starts at most one fall for an unresisted contact.
- `RigBodyContact` owns board-local body/rig transforms, bounded swept motion,
  and support load. It walks the transfer route that `ManeuverSequence`
  commands. Since [ADR 0001](adr/0001-maneuver-phases.md), the sequence
  decides when the rider walks and to which side, and what the sail and hands
  carry in each phase. It uses a torso/head sphere chain, boom/mast
  segments and a bounded sail slab with camber allowance. Cameras and materials
  do not participate in the solve.
- `RiderPresentation` supplies the authored limb reach/support constraints and
  applies the accepted transforms once per physics tick. Feet release before
  stepping, replant only within reach, and hands travel around the mast before
  taking the opposite boom rail. Stable grips follow the accepted rig.
- `SailingDynamics` integrates the contact roll moment. Its input defaults to
  zero for callers that do not supply local rig contact.

Cancelled and reversed maneuvers follow the same supported route. Recovery lays
its mast away from the displaced rider, keeps collision active through swimming
and climbing, and allows the stance to finish its return and regrip after the
existing 4.15-second control-recovery interval. An explicit reset clears contact
load, route, and pose history.

## Verification

The original diagnostic counted 267 canopy, 98 port-boom and 93 starboard-boom
intersecting samples. It is now a regression in `godot/scripts/validate.sh`:
18,256 imported torso/head versus rig samples across loaded/unloaded tacks and
gybes, settling, swimming, climbing, and return have zero intersections.

The physics regression checks a swept blocked swing, the different capacity of
one- and two-foot support, physical roll response, and exactly one authoritative
contact fall. Existing support, limb continuity, hand clearance, recovery, reset,
authored/fallback and camera tests remain part of the suite. Transfer settling
windows were extended to allow the supported walk; geometric tolerances remain
unchanged. A presentation assertion permits swimming limbs to animate while a
collision holds the torso still.

The real-input replay now checks that an interrupted turn regains two-foot
support and finishes the return route with both boom grips. It allows five
additional seconds for that recovery/transfer observation, rather than treating
expiration of the recovery timer as proof of a restored stance.

Run numerical regression:

```bash
./godot/scripts/validate.sh
./go.sh --headless --audio-driver Dummy --log-file /tmp/rig-input.log \
  --script res://tests/rider_input_trials.gd -- rig-contact --subset \
  --sea=2 --view=normal --output-dir=/tmp/windfall-rig-contact
```

Run native rendered evidence (repeat with `--view=first-person`):

```bash
./go.sh --audio-driver Dummy --log-file /tmp/rig-native.log \
  --script res://tests/rider_input_trials.gd -- rig-contact-close realtime \
  --sea=2 --view=close --output-dir=/tmp/windfall-rig-contact
```

Final run with Godot 4.7.2:

| Check | Result | Elapsed |
| --- | --- | --- |
| 53 regression scripts, six input cases, runtime smoke | Pass | 50.8 s |
| Native close-up, six input cases | Pass | 57.5 s |
| Native first-person, six input cases | Pass | 57.9 s |
| Native normal camera, six input cases | Pass | 57.4 s |

All three native replays have identical per-case physics/contact outcomes and no
invariant errors. The headless sandbox emits the existing macOS certificate-store
warning; native logs contain no errors. These checks do not use network services.

Evidence is stored in [playtests/rig-body-contact](playtests/rig-body-contact/).
See `validation.txt`, camera replay JSON, and the maneuver/recovery screenshots.

| Moment | Capture |
| --- | --- |
| Tack transfer ahead of the mast | [Tack transfer](playtests/rig-body-contact/tack-transfer.png) |
| Tack settled on the opposite rail | [Tack settled](playtests/rig-body-contact/tack-settled.png) |
| Interrupted turn, climbing | [Recovery](playtests/rig-body-contact/recovery.png) |
| Supported stance after recovery | [Recovered](playtests/rig-body-contact/recovered.png) |
| First-person after recovery | [First-person recovered](playtests/rig-body-contact/first-person-recovered.png) |

## Limits

These are authored analytic collision proxies, not a deforming sail mesh or a
full rigid-body ragdoll. The imported-triangle regression excludes shader
camber/flutter; the proxy includes a fixed allowance rather than sampling the
shader. The support-load coefficients are game tuning, not calibrated human
biomechanics. Initial spawn/reset can depenetrate an overlapping starting pose;
continuous sweeps govern subsequent motion.

Native replays use injected actions on real engine physics ticks. They establish
repeatable behavior for the recorded cases, not independent human playability,
physical gamepad feel, or every possible sea/wind/input combination. Stepping
forward of the mast can move the sail behind the first-person camera; comfort
still needs human playtesting. Remote authoritative multiplayer continues using
its existing simplified sailing model; this change applies to the local physical
windsurfer and does not claim network-equivalent rig contact.
