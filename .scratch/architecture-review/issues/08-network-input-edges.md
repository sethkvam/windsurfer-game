# 08: Preserve one-shot network input edges (A8)

Legacy ID: A8
State: closed
Category: bug
Finding: F1
Original status: Done (`NetworkContract.INPUT_EDGES`)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f1-multiplayer-runs-a-different-physics-model)

## What to build

Fix `LocalInputSource` edge loss: latch `jump`/`interact` between 30 Hz samples; host keeps edges until simulated

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
