# 23: Keep the chase camera outside the sail after Rematch (A23)

Legacy ID: A23
State: closed
Category: bug
Finding: Playtest
Original status: Done (respawn left the stance on the centreline inside the sail until the first tick; `RiderSim` now settles the spawn stance before the countdown is shown)
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#action-list)

## What to build

After Rematch, the chase camera sits inside the sail for the countdown (owner recording 2026-10-02, 1.5–4.5 s); snap the camera behind the respawned rider

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
