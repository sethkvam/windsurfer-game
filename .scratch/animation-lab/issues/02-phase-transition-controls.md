# 02: Shape animation phases and transitions

State: closed
Status: ready-for-agent
Category: enhancement
Created: 2026-10-03
Source: [Animation Lab later recommendations](../../../docs/animation-lab-handoff.md#later-recommendations)

## What to build

Let animation authors shape entry, hold, and release explicitly, then use that control to polish common jump/landing and tack/gybe transitions.

## Context

The current editor changes pose offsets and shared response parameters. The handoff records a roughly six-tick Sail Grab entry blend and recommends evaluating per-phase weighting. Godot Curve resources are a candidate to assess against the requirement. Authoritative motion timing and trick completion remain owned by RiderSim and TrickController.

## Scope to resolve

Choose the smallest authoring representation that supports the needed phase shaping. Start with a bounded common-motion example and use its result to scope further transition work.

## Acceptance criteria

- [x] Define the phase controls and demonstrate deliberate entry/hold/release shaping on the chosen motion.
- [x] Preserve gameplay-owned timing, scoring, and completion rules.
- [x] Verify the exported profile in actual normal-speed gameplay as well as the lab.
- [x] Inspect common jump/landing and tack/gybe transitions and capture any remaining polish as bounded follow-ups before expanding signature tricks.

## Related issues

- [A25: rider limb presentation](../../architecture-review/issues/25-rider-limb-presentation.md). Coordinate shared limb-blend changes with that issue.
- [01: tack mirroring](01-trick-tack-mirroring.md), which the handoff recommends evaluating first.

## Blocked by

No hard prerequisite recorded in the source. Confirm dependencies during triage.

## Comments

2026-10-03: Captured at the owner's request. The authoring approach and implementation scope still need triage.

2026-10-05 — Triage: schedule after A25's runtime limb fixes, which change the shared limb blends. Start with Sail Grab entry/hold/release as the bounded example.

2026-10-05 — Done: per-pose entry/release curves, demonstrated on Sail Grab. The runtime default now includes them.

- **Representation.** I compared Godot's `Curve` resource with per-phase
  scalars and chose scalars. Each pose's entry and release is
  `{seconds, transition, ease}` in `RiderAnimationTuning.pose_phases`, using
  Godot's built-in Tween curves through `Tween.interpolate_value`. Reasons:
  - A running game has no `Curve` editor; the lab would have needed a custom
    handle widget.
  - `Curve` sub-resources inside the tuning's dictionaries would complicate
    the lab's `duplicate(true)` copy isolation.
  - Twelve curve families (Linear, Sine, Cubic, Back with overshoot, …) times
    four easings cover the shaping needed.

  "Hold" is the authored pose at full weight. How long it lasts stays with
  `TrickController`.
- **Semantics.** On a pose switch (sailing ↔ trick pose, or Airborne ↔ grab),
  leaving a pose uses its release; otherwise the entered pose's entry applies
  (`transition_shape`). Both parts follow the same curve:
  - `RiderStance` moves the torso from where it was to the pose along the
    curve. Once the curve completes it returns to the torso-response chase,
    so the hold settles against rig contact as before.
  - `RiderPresentation` eases the skinned limbs along the same curve in place
    of its 0.22 s smoothstep.

  Hand/foot targets go straight to the pose while a curve runs, so the curve
  isn't applied twice. Without `pose_phases`, the code path is unchanged.
  Gameplay timing, scoring and completion are untouched: the stance only
  reacts to the pose that `RiderSim`/`TrickController` report.
- **Lab.** For trick motions, the inspector's new section "ENTRY & RELEASE"
  has **Shape entry** and **Shape release** toggles. Each has seconds, curve
  and easing, plus a small sketch of the curve. Save, load, export, Play in
  game and capture bundles carry it (it's part of the resource).
  `trick_trial`'s report now records `pose_phases`.
- **Deliberate default change.** `rider_animation_defaults.tres` gains a Sail
  Grab entry of 0.18 s Cubic Out and a release of 0.12 s Quad Out. Everything
  else is as before.
  - Before: the torso settled in about 7 ticks but the hand took 13, with a
    slow start.
  - After: torso and hand move together. The hand is 95 % there in 6 ticks
    and settled by tick 9; the release finishes in 7 ticks.
  - The short release matters in gameplay: there the release plays at
    touchdown (see 05). It also shortens the A25 item-5 window, where the
    stance reports a grip the skin hasn't reached yet.
  - To revert, delete the `pose_phases` block.
- **Verified** (agent-run, Godot 4.7.2, Apple M3 Pro, bare commands):
  - *Backward compatibility.* A per-tick transform hash covered all 24 lab
    clips × both tacks × both rigs (84 series). With the old profile, before
    vs after the code change: 0 series differ (probe 7.1 s). With the new
    default, only the 4 Sail Grab series differ, from tick 54 (grab entry)
    onward.
  - *Headless gameplay.* `trick_trial` Sail Grab passed 6/6 in 1.75 s. Old vs
    new profile give identical takeoff, grab, landing and regrip ticks and
    identical scores (408–440). Peak rig roll is within 2 N·m and end speed
    within 0.03 m/s. The other seven tricks pass (Balanced, both tacks, about
    0.7 s each; Fin Reach 6/6).
  - *Normal-speed rendered `trick_trial`, both tacks, normal + close camera.*
    Balanced 4/4 PASS in 42.2 s, and Accessible and Simulation too (see 04).
    Sheets: [port close](../../../docs/playtests/animation-lab-02/gameplay-port-close-modes.jpg),
    [starboard close](../../../docs/playtests/animation-lab-02/gameplay-starboard-close-modes.jpg),
    [normal camera](../../../docs/playtests/animation-lab-02/gameplay-normal-modes.jpg).
  - *Lab.* Old (top) vs new (bottom), entry ticks 53–63 and release ticks
    146–155, port then starboard:
    [lab-sail-grab-phases](../../../docs/playtests/animation-lab-02/lab-sail-grab-phases.jpg)
    (`lab_sheet.gd`, 1.2 s).
  - *Suites.* `animation_lab_test` passes, with new checks: a linear 0.5 s
    entry is about half way at 0.25 s, and out-of-range phases are rejected.
    `rider_stance_test` passes (presented == headless, 209 contact-blocked
    ticks). The full suite passed 65 tests in 43.3 s. The rig replay subset
    had no invariant errors (1.6 s), and the main-scene smoke passed.
- **Found on the way.** On main, `trick_trial` Sail Grab failed 3/6 (port
  cases), because 10b3149 made `reset_to_spawn` sheet to leeward of the world
  spawn heading. Fixed in a separate commit: the trial now spawns on its port
  heading, as `rider_input_trials` does.
- **Transition inspection and follow-ups.** Lab sheets for jump, tack and
  gybe: [jump-tack-gybe-transitions](../../../docs/playtests/animation-lab-02/jump-tack-gybe-transitions.jpg).
  A per-tick probe measured the largest torso and hand steps.
  - [05](05-lab-grab-release-timing.md): gameplay holds a grab's pose until
    touchdown (label fallback), but the lab releases it 12 ticks earlier.
  - [06](06-jump-takeoff-landing-torso.md): the torso snaps to centre at
    touchdown (4–7 cm, 4–6° in `trick_trial`), and the take-off leaves the
    hang at the 5 cm/tick cap.
  - [07](07-ease-tack-gybe-hand-transfers.md): mast hand transfers run at the
    fixed 7.5 cm/tick cap in all four transfer clips.

  Torso and legs in tacks and gybes showed no pops.
- **Human check** (in [04](04-animation-lab-verification.md)): judge whether
  the quicker Sail Grab entry and the release reads well at normal speed.
