# 27: Measure the host's simulated-rider cost in a full room

State: closed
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

- [x] Record the per-tick cost of `NativeGameServer.step` with eight riders (seven bots) on the current build, alongside the host's frame time.
- [x] Agree a budget during triage. If the measurement exceeds it, reduce `RiderStance` cost and keep `rider_stance_test` passing (displayed and headless riders stay identical).

## Comments

Filed 2026-10-03 from a review of the A6/A7/A20 handoff. The architecture review recorded the stance cost as evidence, but no ticket tracked it after A10 made it matter.

2026-10-05 — Triage: proposed budget is 4 ms of the 16.7 ms host tick for seven simulated riders, a quarter of the frame, which leaves room for rendering on the player's machine. Optimise `RiderStance` only if the measurement exceeds it.

### 2026-10-05 — measured and reduced (Claude)

`godot/tools/measure_host_rider_cost.gd` loads the main scene (islands, ramps,
rails, live wind field) and steps a `NativeGameServer` with one peer and seven
bots, all simulated by the host, once per engine physics frame. It records
1200 ticks after a 60-tick warm-up. Apple M3 Pro, Godot 4.7.2, headless; three
other Godot jobs were running at the same time, so treat the tails as noisy.

| Build | step mean | p50 | p95 | max |
| --- | --- | --- | --- | --- |
| Before (`main` + A28) | 3.88 ms | 3.81 | 5.26 | 6.79 |
| After | 2.29–2.50 ms | 2.27–2.31 | 3.31–4.10 | 6.19–8.65 |

The "after" row spans two runs. That is 8 simulated riders. A real host
simulates 7 (its own rider runs in `WindSurfer`), which is about 2.0–2.2 ms
mean, inside the 4 ms budget. The engine physics frame p50 went from 5.43 ms to
3.19–3.77 ms.

**Where the time went.** Temporary timers around the stance stages (9 riders
including the scene's own player) gave per tick: `_fit_sailing_stance`
2.45 ms of 3.41 ms total stance time, `RigBodyContact.resolve` 0.30, limb
posing 0.39, contact preparation 0.08. The fit ran 24 iterations, and each one
rebuilt joint names by string concatenation, looked them up, recomputed limb
reaches and recomputed the boom grip targets.

**Change.** Only the torso moves inside the fit loop, so each contact's joint,
target and reach are now gathered once per tick. The loop also stops at a fixed
point, when an iteration leaves the torso exactly where it was. Both changes
are exact: the A28 probe trajectories and the bot speeds after 20 s are
unchanged to the printed precision. Fit time fell to 1.01 ms and total stance
time to 1.86 ms.

Still green: rider_stance (presented rider identical to headless), rider_sim
(determinism), rider_contact, rig_body_contact_repro, test_wind_surfer,
recovery_feedback, animation_lab (46 replay cases) and the CI rig input replay
(no invariant errors).

The remaining large cost is `RigBodyContact.correction` inside the fit loop and
the 1 cm sweeps in `resolve`. Leave them until the budget is under pressure
again.
