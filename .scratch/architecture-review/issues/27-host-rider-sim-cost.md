# 27: Measure the host's simulated-rider cost in a full room

State: open
Status: ready-for-agent
Category: enhancement
Finding: F7
Filed: 2026-10-03
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f7-rig-body-contact-depends-on-the-presentation-rig)

## What to build

Measure how much of each host physics tick the simulated riders take in a full room, and reduce `RiderStance` cost only if that exceeds an agreed budget.

## Blocked by

None.

## Context

A20 put the stance solver inside every rider's `RiderSim`. On 2026-09-29 a headless rider step measured 0.26 ms in a tight loop (0.047 ms before A20) and 0.75–1.4 ms when interleaved with engine frames. A10 then made the host step one `RiderSim` per remote rider and bot at the 60 Hz physics rate (`NativeGameServer._simulate_player`, driven from `NetworkGameplayBridge._physics_process`). Solo activities with bots run through the same server, so this cost lands on the player's machine too.

At the interleaved figures, seven simulated riders would take about 5–10 ms of a 16.7 ms tick. Nobody has measured the current build.

The review names the likely hot spots: string-keyed joint lookups inside the stance's 24 fit iterations, and the 1 cm body/rig contact sweeps.

## Acceptance criteria

- [ ] Record the per-tick cost of `NativeGameServer.step` with eight riders (seven bots) on the current build, alongside the host's frame time.
- [ ] Agree a budget during triage. If the measurement exceeds it, reduce `RiderStance` cost and keep `rider_stance_test` passing (displayed and headless riders stay identical).

## Comments

Filed 2026-10-03 from a review of the A6/A7/A20 handoff. The architecture review recorded the stance cost as evidence, but no ticket tracked it after A10 made it matter.

2026-10-05 — Triage: proposed budget is 4 ms of the 16.7 ms host tick for seven simulated riders, a quarter of the frame, which leaves room for rendering on the player's machine. Optimise `RiderStance` only if the measurement exceeds it.
