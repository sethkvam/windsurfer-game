# 14: Split GameHUD into per-concern panels (A14)

Legacy ID: A14
State: open
Status: ready-for-agent
Category: enhancement
Finding: F3
Original status: Open
Migrated: 2026-10-02
Source commit: 3ec654bdac319611a5bd84d271b7feb2aa20bb60
Source: [Architecture review](../../../docs/ARCHITECTURE_REVIEW.md#f3-gamehud-is-too-large)

## What to build

Split `GameHUD` into per-concern panels fed by one telemetry snapshot

## Blocked by

No prerequisite recorded in the source. Confirm during triage.

## Acceptance criteria

- [ ] Split GameHUD into per-concern panels fed by one telemetry snapshot.

## Comments

Migrated from the architecture review on 2026-10-02. Original wording and status are preserved above.

2026-10-05 — Triage: now worth doing. Photo mode, sail size and skill challenges (A19, game-feel 03) all add HUD, and `game_hud.gd` is 1209 lines. Split first so those features land in their own panels.
