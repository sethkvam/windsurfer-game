# 43: Publish one RiderSim observation per step

State: open
Status: ready-for-agent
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

## Context and artifacts

[Detailed consumer and water-contact notes](../review-2026-10-13.md#candidate-5--completed-step-observation-and-water-contact) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#observation)

Inventory presenter calls in sailing, recovery and grinding, plus reset,
smooth-snap and trick-clear operations before replacing the callback interface.
`RiderStance._recovery_water_position`,
`RiderPresentation.water_contact_position`, and main's recovery-feedback
callback currently reconstruct or transform the recovery position. Main projects
the world point onto the sampled wave and returns it in board-local space.

Define observation lifetime, water-contact coordinate space and sample time
explicitly. Preserve telemetry cadence and immediate recovery-phase publication.
Measure copying/allocation at the proposed boundary; avoid a large per-tick
detached snapshot when a smaller completed-step view will serve the consumers.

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

2026-10-13 — Added the consumer inventory boundary and water-contact coordinate
chain to the handoff, alongside the original report and focused check pointers.

2026-11-23 — Triage (audit-2026-11/23): ready-for-agent. The criteria are specific and need no owner input. Water contact is still reconstructed in three places (`RiderStance`, `RiderPresentation`, `main.gd`). Note that the audit's decision 13 keeps the unread telemetry fields, so the observation must keep publishing them. Independent of A42.
