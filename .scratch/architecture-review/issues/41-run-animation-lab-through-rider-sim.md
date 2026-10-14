# 41: Drive Animation Lab motion through RiderSim

State: open
Status: needs-triage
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

- [ ] Lab tacks, gybes and reversals follow the same wind-target decision and
      maneuver phases as gameplay on both sides.
- [ ] Pumping and recovery samples use simulation output rather than copied
      runtime formulas.
- [ ] Scrubbing, looping and replay produce repeatable frames using fixed
      initial conditions and timestep; draft tuning, capture and save/load work.
- [ ] A focused regression compares lab samples with gameplay simulation for
      equivalent inputs, including a held rig angle different from wind target.
- [ ] Record rendered lab verification separately from gameplay and owner
      animation-quality evidence; retain the checks in
      [Animation Lab verification](../../animation-lab/issues/04-animation-lab-verification.md).

## Comments

2026-10-13 — Captures both the simulation-sharing proposal and the tack defect.
Standalone stance fixtures may still stage poses, but must provide the declared
inputs and must be identified as fixtures.

2026-10-13 — Preserved the defect reproduction path, replay constraints and
original report. Validation starting points and evidence limits are in the linked
handoff; no new rendered or gameplay verification was performed while filing.
