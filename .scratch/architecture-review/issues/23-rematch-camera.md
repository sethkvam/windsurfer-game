# 23: Keep the chase camera outside the sail after Rematch (A23)

Legacy ID: A23
State: closed
Category: bug
Finding: Playtest
Original status: Done (respawn left the stance on the centreline inside the sail until the first tick; `RiderSim` now settles the spawn stance before the countdown is shown)
Migrated: 2026-10-02
Source commit: 0a34a5c8e9aa7cd92a86347b826d868462b3976f
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#action-list)

## What to build

After Rematch, the chase camera sits inside the sail for the countdown (owner recording 2026-10-02, 1.5–4.5 s); snap the camera behind the respawned rider

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.
