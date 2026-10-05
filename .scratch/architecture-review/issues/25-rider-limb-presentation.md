# 25: Improve unnatural rider limbs and trick transitions (A25)

Legacy ID: A25
State: open
Status: ready-for-human
Category: bug
Finding: Playtest
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#action-list)

## What to build

Rider arms/legs look unnatural (owner screenshot 2026-10-02): wishbone/upside-down-U legs from a bow-legged authored skeleton (knees wider than hips and feet) and knee IK; shorts read narrow-at-hip/wide-at-knee because rigid segments are posed and stretched by `RiderPresentation._pose_segment`; arms slightly uncanny (rigid segments, elbow pole). Tricks rotate whole limbs rigidly and pop back to IK. Decide between re-authoring the Blender rider (proportions, shorts, skinned mesh) and runtime fixes (pole vectors, no segment stretch, IK trick limbs with blends); verify with Animation Lab and gameplay renders on both tacks

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Context

The source records an owner screenshot dated 2026-10-02 and a pending choice between authored-rider changes and runtime fixes. Its full symptom and option list is preserved above. Reassess the current Animation Lab and gameplay behavior before choosing the implementation.

## Acceptance criteria

- [x] Decide between re-authoring the Blender rider and runtime limb-presentation fixes.
- [x] Verify rider limbs and trick transitions with Animation Lab and gameplay renders on both tacks.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-03: Related Animation Lab follow-ups now track [tack mirroring](../../animation-lab/issues/01-trick-tack-mirroring.md) and [phase/transition controls](../../animation-lab/issues/02-phase-transition-controls.md). Coordinate shared limb-blend work with those issues.

2026-10-05 — Decision (owner): runtime fixes first (pole vectors, no segment stretch, IK-driven limbs during tricks with blends), verified in the Animation Lab and gameplay renders on both tacks. Re-authoring the Blender rider gets its own follow-up, decided once the runtime result has been rendered.

2026-10-05 — Runtime fixes implemented in `RiderPresentation` only. `RiderStance`
is unchanged.

- **Root cause.** The presentation copied the stance's segment proxies straight
  onto the skinned MPFB skeleton. The stance's joint table doesn't match the
  imported bones: the real knee sits 9 cm from the table's knee, the real
  shoulder and elbow 8–12 cm off, and the real shin is 0.44 m against the
  table's 0.37 m. As a result the calf and forearm bones started away from where
  the thigh and upper arm ended. Measured over the Animation Lab clips, the
  knee joints opened by 9–16 cm and the elbows by 13–25 cm, and the skin
  stretched across those gaps. That stretch is the "narrow at the hip, wide at
  the knee" shorts and the odd arms. The authored rest pose also turns both feet
  and knees out by about 90°. The old shortest-arc segment rotation kept that
  turn-out, which produced the wishbone.
- **What changed.** Each skinned limb is now solved as a two-bone chain on the
  bones' own lengths. The proxies still supply the hand/foot target and the bend
  direction, so contact logic and its tests are untouched.
  - Joints turn only about their hinge.
  - A target out of reach stops short; nothing stretches. Proxy stretch is gone.
  - Feet point where the rider faces, and knee poles follow the toes.
  - Elbow poles point down and out, as in the authored rest.
  - The skinned arm is about 0.6 m to the palm, but the stance allows 0.75 m.
    The shoulder therefore swings up to 32° about the collarbone toward a boom
    the arm can't reach, and the hand continues the forearm.
  - Entering, switching (the grab starts mid-air) and leaving a trick pose eases
    the hand/foot targets and bends over 0.22 s.
- **Measured (Animation Lab clips, old → new).**
  - Knee/elbow joint gap: up to 0.16/0.25 m → 0.
  - Worst single-frame hand/foot jump at trick entry or landing: 0.31–0.46 m →
    0.03–0.05 m.
  - Gripping palm off the boom: easy reach 5.2 → 0 cm, planing 8.7 → 5.7 cm,
    recovery 5.2 → 0 cm.
- **Renders.** Each image shows before on top and after below. The Animation
  Lab cells use the default tuning; the gameplay sheets are `trick_trial`
  rendered, Balanced mode, close view.
  - Sailing, columns close / back / top:
    [port](../../../docs/playtests/a25-limbs/sailing-port.png),
    [starboard](../../../docs/playtests/a25-limbs/sailing-starboard.png).
  - Tack, ticks 30–230:
    [from port](../../../docs/playtests/a25-limbs/tack-from-port.png),
    [from starboard](../../../docs/playtests/a25-limbs/tack-from-starboard.png).
  - Sail Grab, approach / launch / hold / land / settle:
    [port](../../../docs/playtests/a25-limbs/sail-grab-port.png),
    [starboard](../../../docs/playtests/a25-limbs/sail-grab-starboard.png).
  - Fin Reach, same phases:
    [port](../../../docs/playtests/a25-limbs/fin-reach-port.png),
    [starboard](../../../docs/playtests/a25-limbs/fin-reach-starboard.png).
  - Gameplay. Rows are port before/after, then starboard before/after; columns
    are entry, hold, landing and sailing:
    [Sail Grab](../../../docs/playtests/a25-limbs/game-sail-grab.png),
    [Fin Reach](../../../docs/playtests/a25-limbs/game-fin-reach.png).
    Its close camera often looks through the sail; the hold column is the
    clearest.
- **Verification.** Agent-run, Godot 4.7.2, Apple M3 Pro, each a bare command.
  All of these pass:
  - `rider_presentation`, `rider_contact`, `rider_customization`,
    `presentation`, `asset_import`, `first_person`, `sailing_realism`,
    `test_wind_surfer` and `integration_smoke`.
  - `rider_transfer_clearance`: 23,088 hand frames, 0 intersections, 2.8 s.
  - `rig_body_contact_repro`: 18,256 samples, no errors, 1.9 s.
  - `animation_lab_test`: 46 replay cases, 9.2 s.
  - `trick_trial` headless: Sail Grab 6/6 in 2.0 s, Fin Reach 6/6 in 1.8 s.
  - Rendered `trick_trial`, both tacks: about 22.5 s per trick.
  - `rider_stance_test`, presented == headless (209 contact-blocked ticks).
  - The rig input replay subset: no invariant errors, 1.7 s.
  - The main-scene smoke.
- **What the runtime fixes cannot fix (input to [A30](30-reauthor-blender-rider.md)).**
  1. *Hip skin.* Turning the legs in about 90° from the turned-out rest makes
     linear skinning bulge the buttock/shorts on the twisted side, most visible
     from behind. Turning only half way brought the wishbone back, so I kept
     the full turn. A rest pose with feet and knees forward fixes this at the
     source.
  2. *Arm length.* The skinned arms are about 0.15 m shorter than the
     stance's arm reach. Even with the collarbone swing, a gripping palm can sit
     5–6 cm off the boom while planing or pumping and up to 13 cm mid-tack/gybe.
     Arms also read as nearly straight whenever the stance holds the boom at
     full reach. Re-authoring should make the bones and the stance's joint table
     agree. The table is checked against the GLB's `Pose*` anchors, so that also
     means re-exporting the anchors.
  3. *Wrists and hands.* The wrists don't bend; hands extend the forearm.
     There's no grip-specific hand orientation and still no finger articulation.
  4. *Trick poses.* These are still the rigid-rotation targets. The shipped
     tuning sets no per-pose limb targets, only Sail Grab offsets. A whole-limb
     rotation now drives the IK end point and bends knees forward instead of
     outward, but the poses themselves are unchanged. In the renders, Fin
     Reach's hand stays near the boom rather than reaching for the fin. That is
     authoring work for the Animation Lab (per-pose hand/foot targets), not a
     presentation fix.
  5. *Blend vs contact.* For the 0.22 s blend after landing, the stance already
     reports both hands gripping while the skinned hand is still easing onto
     the boom. This is presentation-only and intended, but a strict
     palm-on-boom check would flag those frames.

`ready-for-human`. Compare the before/after images above, and ideally Sail Grab
and Fin Reach in game on both tacks. Judge whether the legs, shorts and arms now
read naturally and whether trick entry and landing look smooth. Then decide A30,
taking items 1 and 2 above into account.

2026-10-05 — Animation Lab [02](../../animation-lab/issues/02-phase-transition-controls.md)
lets a pose replace the 0.22 s limb blend with an authored entry/release curve,
shared with the torso. A pose without one keeps the blend described above.
Sail Grab now uses a 0.18 s entry and a 0.12 s release, which also shortens
item 5's window.
