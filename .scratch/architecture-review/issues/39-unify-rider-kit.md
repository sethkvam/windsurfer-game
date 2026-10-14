# 39: Resolve and present the rider's kit once

State: closed
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 1 (Strong)

## Problem and intended behavior

Board, sail size and sailing realism were resolved separately across settings,
simulation, presentation and networking. A Skill trial's borrowed board reached
the local rider but network input still sent the saved board. One Kit value
should carry the effective choices through simulation and networking, with one
presentation entry point for local and remote riders.

## Acceptance criteria

- [x] Share kit choices, derived values and validation across settings, profile,
      simulation and network boundaries.
- [x] Send the borrowed board with input and restore the saved kit when returned.
- [x] Share board and sail presentation between local and remote riders.
- [x] Define Kit in the domain glossary and add focused regression coverage.

## Comments

2026-10-13 — Filed as completed: commit `c334cab` already implements this
candidate. Current source inspection confirms `godot/physics/kit.gd`,
`godot/player/kit_visuals.gd`, `WindSurfer.kit`, and `LocalInputSource._kit`.
`godot/tests/test_wind_surfer.gd` covers borrowing, sending and returning a board;
profile and network tests cover kit persistence and transport. Tests were
inspected, not rerun while filing this issue. The glossary calls this **Kit**.

The separate time-of-day validation inconsistency remains tracked in
[A46](46-share-settings-choice-bounds.md). Activities can reuse this completed
work in [A40](40-declare-activity-conditions.md).

2026-10-13 — Owner confirmed candidate 1 is done. Preserve that disposition
and its resolved borrowed-board network-input defect. The
[review handoff](../review-2026-10-13.md#disposition-and-defect-coverage) maps
all three original defects; the
[original diagram](../artifacts/2026-10-13/architecture-review.html#gear)
documents the earlier duplication. Its “gear” terminology predates the accepted
Kit glossary entry and its recommendation predates this completion.
