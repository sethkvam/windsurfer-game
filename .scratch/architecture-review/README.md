# Architecture review issues

The 26 actions A1–A26 from the September 2026 architecture review were migrated here on 2026-10-02, preserving one ticket per action and the original A-numbers. The [architecture review](../../docs/ARCHITECTURE_REVIEW.md) retains the findings, decisions, measurements, and resolution evidence.

At migration, 12 actions were open or backlog and 14 were done. Each issue file is authoritative for its current state; `Original status:` records the imported wording. Open items start as `needs-triage` because the source did not establish agent readiness. Completed records use `State: closed` and carry their original completion evidence and caveats.

The source suggested working on A11, then A24, then the rest. This is a priority suggestion; explicit prerequisites are linked in the individual tickets. A19 and A21 retain their backlog status in `Original status:`.

## Find work

Read the issue's full body and its source finding before triaging it. Discover open items from the repository root:

```sh
rg -l '^State: open$' .scratch/architecture-review/issues
```

A-number references resolve by the matching zero-padded filename prefix: A11 is ticket 11. Set the issue's triage role in `Status:`; record completion by changing `State:` to `closed` and append the outcome and evidence under `## Comments`.

## Migration inventory

This index maps every original action to its ticket. Current status lives in each ticket.

| Original ID | Ticket | Source finding |
| --- | --- | --- |
| A1 | [01: Run uncoached first-session playtests](issues/01-first-session-playtests.md) | Milestone |
| A2 | [02: Use sandbox-compatible test scratch paths](issues/02-test-scratch-paths.md) | F5 |
| A3 | [03: Add PASS output to silent tests](issues/03-silent-test-pass-output.md) | F5 |
| A4 | [04: Run headless Godot validation in CI](issues/04-headless-godot-ci.md) | F5 |
| A5 | [05: Share Godot discovery with the launcher](issues/05-launcher-godot-discovery.md) | F5 |
| A6 | [06: Drive WindSurfer through RiderIntent](issues/06-rider-intent.md) | F2 |
| A7 | [07: Extract the headless RiderSim](issues/07-headless-rider-sim.md) | F2 |
| A8 | [08: Preserve one-shot network input edges](issues/08-network-input-edges.md) | F1 |
| A9 | [09: Align network sail and trick inputs](issues/09-network-sail-trick-inputs.md) | F1 |
| A10 | [10: Run shared rider physics on the host](issues/10-host-rider-physics.md) | F1 |
| A11 | [11: Synchronize multiplayer weather and simulation time](issues/11-multiplayer-weather-clock.md) | F1 |
| A12 | [12: Cache grind rails and sailing tuning](issues/12-cache-rails-tuning.md) | F4 |
| A13 | [13: Reduce telemetry copying and publication frequency](issues/13-telemetry-publication.md) | F4 |
| A14 | [14: Split GameHUD into per-concern panels](issues/14-hud-panels.md) | F3 |
| A15 | [15: Run the test suite in one Godot process](issues/15-single-process-test-runner.md) | F5 |
| A16 | [16: Choose storage for playtest evidence](issues/16-playtest-evidence-storage.md) | F6 |
| A17 | [17: Replay the best Windward Circuit lap as a ghost](issues/17-ghost-replays.md) | Ideas |
| A18 | [18: Improve real-physics bots](issues/18-real-physics-bots.md) | Ideas |
| A19 | [19: Scope later sailing and presentation features](issues/19-later-feature-ideas.md) | Ideas |
| A20 | [20: Move rider stance physics out of presentation](issues/20-headless-rider-stance.md) | F7 |
| A21 | [21: Prototype massive physically rideable waves](issues/21-big-wave-condition.md) | Ideas |
| A22 | [22: Fix the disappearing sail canopy](issues/22-sail-visibility.md) | Playtest |
| A23 | [23: Keep the chase camera outside the sail after Rematch](issues/23-rematch-camera.md) | Playtest |
| A24 | [24: Fix recovery into a rig-contact deadlock](issues/24-recovery-rig-deadlock.md) | F1 |
| A25 | [25: Improve unnatural rider limbs and trick transitions](issues/25-rider-limb-presentation.md) | Playtest |
| A26 | [26: Keep Freeride active until End session is chosen](issues/26-freeride-session-ending.md) | Playtest |

## Filed after migration

| Ticket | Source finding |
| --- | --- |
| [27: Measure the host's simulated-rider cost in a full room](issues/27-host-rider-sim-cost.md) | F7 |
| [28: Stop the mast route looping while the board luffs head to wind](issues/28-luffing-route-loop.md) | A24 fix |
| [29: Keep big-wave contact usable around islands and reef shelves](issues/29-big-wave-reef-contact.md) | A21 prototype |
| [30: Decide whether to re-author the Blender rider](issues/30-reauthor-blender-rider.md) | A25 decision |
| [31: Keep event pickups and markers on the moving sea](issues/31-event-items-on-swell.md) | A11 follow-up |
| [32: Make an overpowered sail cost speed, not only catapults](issues/32-overpowered-sail-model.md) | A19 sail size |
| [33: Show remote riders' sail size](issues/33-remote-sail-size.md) | A19 sail size |
| [34: Keep a riding rider from stalling or sailing backward off the wind](issues/34-riding-rider-stalls-off-the-wind.md) | A18 bots |
| [35: Stop riders being catapulted as the sail comes across in a turn](issues/35-turn-catapults-mid-route.md) | A34 fix |
| [36: Stop a hiked-out rider falling backward as a tack begins](issues/36-tack-entry-falls-backward.md) | A35 fix |
| [37: Stop a slow bot retrying the same failed tack](issues/37-bot-slow-tack-loop.md) | A36 fix |
| [38: Stop a bot near land turning a slow bear-away back into a tack](issues/38-bot-tacks-into-land-loop.md) | A37 fix |
| [47: Send the host's weather only when it changes](issues/47-send-host-weather-on-change.md) | A11 caveat |
| [48: Run a client's world clock a round trip ahead of the host's snapshots](issues/48-lead-client-clock-by-round-trip.md) | A11 caveat |
| [49: Split the suite across parallel workers](issues/49-parallel-suite-workers.md) | Suite health check |

## October 13 architecture candidates

These tickets preserve the seven candidates from the thread's architecture
review, plus its remaining standalone settings finding. Strength is the review's
assessment, not an implementation priority or readiness decision. Current state
is recorded in each ticket; candidate 1 was already implemented in `c334cab`.

The [review handoff and source map](review-2026-10-13.md) retain the notes,
defect dispositions, prerequisites and focused validation starting points.
The [original HTML report](artifacts/2026-10-13/architecture-review.html) and
[original final response](artifacts/2026-10-13/review-summary.md) are preserved
in the repository. The report is historical: candidate 1 is complete, and its
styling and Mermaid diagrams require CDN access. A41 owns the remaining lab
tack defect; A46 owns the latent settings-bound defect. The borrowed-board
network defect is retained as resolved evidence in A39.

| Candidate | Ticket | Review assessment |
| --- | --- | --- |
| 1 | [39: Resolve and present the rider's kit once](issues/39-unify-rider-kit.md) | Strong; completed |
| 2 | [40: Have activities declare their session conditions](issues/40-declare-activity-conditions.md) | Strong |
| 3 | [41: Drive Animation Lab motion through RiderSim](issues/41-run-animation-lab-through-rider-sim.md) | Strong; includes tack defect |
| 4 | [42: Give ManeuverSequence full ownership of the change of sides](issues/42-complete-maneuver-sequence-ownership.md) | Worth exploring; owner playtest prerequisite |
| 5 | [43: Publish one RiderSim observation per step](issues/43-publish-rider-step-observation.md) | Worth exploring |
| 6 | [44: Centralize personal records and time formatting](issues/44-centralize-personal-records.md) | Worth exploring |
| 7 | [45: Simplify GameEvents around telemetry and rider events](issues/45-simplify-game-events.md) | Speculative |
| Settings finding | [46: Share settings choice bounds between profile and runtime](issues/46-share-settings-choice-bounds.md) | Latent validation defect |

## Related work

[Animation Lab follow-ups](../animation-lab/README.md) capture the remaining mirroring, phase shaping, draft free-play, and verification work. See [all tracked work](../README.md) to discover open issues across workstreams.
