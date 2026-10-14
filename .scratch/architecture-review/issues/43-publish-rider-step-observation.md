# 43: Publish one RiderSim observation per step

State: open
Status: needs-triage
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 5 (Worth exploring)

## Problem and proposal

`godot/player/wind_surfer.gd` forwards simulation state and presentation callbacks,
while its telemetry builder reads many sim fields individually. Water contact is
also reconstructed by stance, presentation and `godot/main.gd`.

Expose one coherent observation after each `RiderSim` step for presentation,
telemetry, the host and Animation Lab. Review `rider_sim.gd`,
`rider_presentation.gd`, `wind_surfer.gd` and the water-contact callback in
`main.gd`; compute water contact at its authoritative source.

## Acceptance criteria

- [ ] Consumers read a coherent completed-step result, with explicit lifetime
      and ownership so presentation cannot mutate authoritative simulation state.
- [ ] Replace forwarding properties and callbacks made redundant by the result.
- [ ] Recovery splashes, foam and rings share the same water contact position.
- [ ] Preserve the existing telemetry/network contracts unless a separately
      documented compatibility change is necessary.
- [ ] Focused coverage checks presented/headless agreement and recovery contact;
      verify the design avoids unnecessary per-tick copying or allocation.

## Comments

2026-10-13 — Proposal for triage. Coordinate with
[A41](41-run-animation-lab-through-rider-sim.md) and
[A42](42-complete-maneuver-sequence-ownership.md) if pursued; neither needs to
wait for a broad observation refactor to fix a specific defect.
