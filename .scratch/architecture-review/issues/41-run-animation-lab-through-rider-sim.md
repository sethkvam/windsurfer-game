# 41: Drive Animation Lab motion through RiderSim

State: open
Status: ready-for-human
Category: bug
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 3 (Strong)

## Problem and proposal

`godot/tools/animation_lab/catalog.gd` recreates pumping, turn and recovery
motion. It never supplies `sail_target_angle`, so staged tacks can fall back to
the held rig angle rather than the wind target required by
[ADR 0001](../../../docs/adr/0001-maneuver-phases.md).

Drive a headless `RiderSim` with deterministic scripted intents and sample its
presentation frames. Use `godot/tools/maneuver_probe.gd` as an existing example;
review the lab's `catalog.gd` and `replay.gd` integration.

## Defect evidence and reproduction

[Detailed input chain and replay notes](../review-2026-10-13.md#candidate-3--animation-lab-and-tack-defect) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#lab)

`Catalog.sample` constructs a Frame whose `sail_target_angle` remains `NAN`.
`RiderStance.advance` passes it to `ManeuverSequence.command`, which explicitly
uses the held rig angle for `NAN`; runtime `RiderSim._advance_stance` assigns
the wind target. This is source-confirmed input drift. Runtime handling impact
still needs a focused reproduction: choose a held rig and wind target on
different sides, compare the resulting route/phase, and mirror both tacks.

The current replay restarts for backward seeks, warms the stance for 45 ticks
and pins shaders to its 60 Hz playhead. Preserve deterministic seeking and
baseline/draft tuning comparison. A narrow input correction can precede shared
simulation; fixing this defect does not depend on A42 or A43. Keep pose fixtures
explicit and keep simulation-backed clips driven by the real sim.

## Acceptance criteria

- [x] Lab tacks, gybes and reversals follow the same wind-target decision and
      maneuver phases as gameplay on both sides.
- [x] Pumping and recovery samples use simulation output rather than copied
      runtime formulas.
- [x] Scrubbing, looping and replay produce repeatable frames using fixed
      initial conditions and timestep; draft tuning, capture and save/load work.
- [x] A focused regression compares lab samples with gameplay simulation for
      equivalent inputs, including a held rig angle different from wind target.
- [x] Record rendered lab verification separately from gameplay and owner
      animation-quality evidence; retain the checks in
      [Animation Lab verification](../../animation-lab/issues/04-animation-lab-verification.md).

## Comments

2026-10-13 — Captures both the simulation-sharing proposal and the tack defect.
Standalone stance fixtures may still stage poses, but must provide the declared
inputs and must be identified as fixtures.

2026-10-13 — Preserved the defect reproduction path, replay constraints and
original report. Validation starting points and evidence limits are in the linked
handoff; no new rendered or gameplay verification was performed while filing.

2026-10-14 — Implemented. Tacks, gybes, the cancelled tack, pumping and both
wipeouts now sail a headless `RiderSim`. `tools/animation_lab/sim_clip.gd`
steps it from one scripted `RiderIntent` per tick: steady wind on flat water,
steering onto `maneuver_probe.gd`'s turn headings, a 1 Hz pump at 5 m/s, or
`begin_wipeout` at 0.65 s. The lane shows the sim's own stance
(`RiderPresentation.restart_preview(tuning, sim_stance)`). The board is kept
facing −Z for the lab cameras, and the wind and force vectors are turned into
that frame. The copied pump, turn and recovery formulas are gone from
`catalog.gd`. The remaining clips (reach, planing, chop, air, rails) are
labelled pose fixtures and declare `sail_target_angle` equal to the rig they
hold. The status line and capture `claim` say which kind each clip is.

- **Replay.** Seeking back rebuilds the sim and sails a 4 s lead-in, so
  scrubbing, looping, draft tuning, capture and save/load replay identical
  frames. The draft lane's tuning goes to the sim's stance.
- **Clip lengths and markers follow the sim at 11 m/s.** Tack 7.5 s
  (Depower 0.65, Carry 2.8, Sheet in 5.6, Settle 6.65), gybe 6.0 s, cancelled
  tack 6.3 s. The old 5.5 s tack fixture ended before the real walk round
  the mast finishes (about 6.6 s). The recovery clips' `side` now means the
  sail's side on the tack being sailed (port +1), as everywhere else.
- **The input drift, reproduced.** In the port tack the route holds the rig
  on its old side while the wind target has crossed for 112 ticks (104 on
  starboard; 77 / 60 in the gybes). The route follows the target throughout.
  To check its effect, I sent `NAN` from `RiderSim._advance_stance` (rig
  fallback) on a scratch run: plain tacks and gybes walked the same route, so
  the drift changes handling only where the target swings back mid-route.
  Gameplay was never affected; the lab now gets the same inputs as gameplay
  in every case.
- **Regression** (`animation_lab_test.check_simulated_clips`), every
  simulated clip on both tacks: the lane shows the sim's stance; it matches
  a headless `SimClip` on the same script tick for tick (rider transform,
  rig, route stage, sequence phase); turns finish with both hands on the
  boom on the right side; the walk follows the wind target while the rig is
  held opposite; phase markers are within 0.3 s of the sim's route stages.
  Breaking the stance binding fails it (checked by reverting it locally).
- **Checks** (bare Godot 4.7.2, Apple M3 Pro): `animation_lab_test` passed
  in 21.8 s (simulated-clip check 3.7 s); full suite 74/74 in 93.7 s;
  `trick_trial` 6/6 in 2.0 s; rig input replay 6 cases, no invariant errors,
  1.9 s; main-scene smoke clean.
- **Rendered lab** (`capture_animation_lab.gd`, windowed, 23 motions in
  13.2 s): tack, gybe and catapult frames render the sim's stance. This is lab
  verification only. Owner animation-quality and handling evidence stays with
  [Animation Lab 04](../../animation-lab/issues/04-animation-lab-verification.md)
  and [playtest 01](../../playtests/issues/01-game-feel-and-recovery-session.md).

`ready-for-human`: look at the sim-driven tack, gybe, cancelled tack,
pumping and wipeouts in the lab on both tacks (see Animation Lab 04).
