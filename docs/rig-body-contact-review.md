# Rig/body contact review — 15 September 2026

Update, 16 September: the contact implementation and current verification are
recorded in [Rig/body contact](rig-body-contact.md). The review below preserves
the original defect and its reproduction; its unfixed status is historical.

The two screenshot opportunities have different current status. Shared physical
waves and board support already exist; rider maneuver animation still lacks an
essential physical constraint. The boom and sail can cross the rider's torso and
head. Clearer first-person framing does not correct that defect.

## Confirmed gap

`WindSurfer._update_sail_rotation()` interpolates the sail across a maneuver.
`RiderPresentation._fit_sailing_stance()` fits the rider to hand and foot targets,
but does not constrain the torso/head against the rig. `SailingDynamics` already
computes wind-driven counterbalance and wipeout risk, but it receives no rig/body
contact state. The character's board collision does not supply that missing
contact.

The existing transfer-clearance test checks hands against the canopy, mast and
torso. It does not check boom contact with the body or head. Its passing result
therefore cannot establish that the rider clears the rig.

The new, deliberately failing diagnostic `rig_body_contact_repro.gd` reuses the
imported-triangle intersection checks for torso/head versus both booms, mast and
canopy. Four three-second pose sweeps exercise both tack and gybe directions,
after two seconds of settling. On the current restored implementation it finds:

| Obstacle | Intersecting body/obstacle frames |
| --- | ---: |
| Sail canopy | 267 |
| Port boom | 98 |
| Starboard boom | 93 |

These are repeated intersecting samples, not 458 separate impacts. The diagnostic
ran in approximately 0.4 seconds. It does not measure impact force, include shader
camber, or prove behavior under live controls.

## Revised implementation priority

Make rig/body contact part of the physical state before adding more animation
polish. A controlled maneuver should reposition the rider, release/replant feet
and transfer grips while maintaining clearance. Contact should load the supported
stance and counterbalance. If available support cannot resist the contact, use
the existing authoritative fall and recovery state. A collision need not always
cause a fall, but it must never be resolved by passing through the rider.

Start with simple authored collision volumes: body/head capsules, boom segments,
mast, and a bounded sail surface with allowance for camber. Resolve swept motion
on physics ticks so a fast swing cannot skip the body between samples. Keep
`WindSurfer` responsible for contact outcomes and `SailingDynamics` responsible
for roll. Feed the resulting stance/contact state to the presentation. Camera
mode, transparency and visual quality must not change contact outcomes.

The acceptance cases are ordinary turns in both directions, a fast loaded swing,
an interrupted/reversed transfer, recovery and respawn. They must establish body
clearance, real foot support, finite limb lengths, reachable grips and a single
fall transition when support is lost. Native close-up and normal-camera input
replays remain necessary in addition to numerical checks.

## Work retained

A presentation-only correction was prototyped and discarded. It eliminated the
focused body intersections, but broader checks exposed foot sliding, incomplete
regrips and recovery discontinuities. It is not retained as a fix. Rider gameplay
and presentation remain at the pre-prototype implementation; earlier framing and
sail-window changes are preserved. The collision fix remains unimplemented.

After removing the prototype, all 51 existing regression scripts and the main
scene smoke passed in 30.0 seconds. The retained diagnostic separately reproduced
the counts above in 0.342 seconds. Passing the existing suite does not supersede
that known failure.

The diagnostic is outside the normal validation suite because it reproduces this
known defect. Run it explicitly; exit status 1 is expected until contact is fixed:

```bash
./go.sh --headless --audio-driver Dummy --log-file /tmp/rig-body-contact.log \
  --script res://tests/run_tests.gd -- rig_body_contact_repro
```
