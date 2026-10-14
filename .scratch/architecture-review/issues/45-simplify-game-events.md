# 45: Simplify GameEvents around telemetry and rider events

State: open
Status: needs-triage
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 7 (Speculative)

## Problem and proposal

`godot/core/game_events.gd` combines a useful telemetry schema and rider moments
with potentially unused or single-producer/single-consumer signals. The review
also found guarded event dispatch that silently drops unknown names, and manual
audio connections alongside an audio event table.

Inventory actual producers and consumers before changing the bus. Consider
direct connections for proven local pairs and table-driven audio wiring in
`godot/audio/audio_director.gd` and `audio_tuning.gd`. Inspect dispatch in
`godot/player/wind_surfer.gd` and course updates in `course_director.gd`.

## Acceptance criteria

- [ ] Record a producer/consumer inventory, including tests and dynamic signal
      connections, and justify each removal or direct connection.
- [ ] Preserve telemetry schema and broadcast rider events used across systems.
- [ ] Unknown rider event names produce an actionable development failure.
- [ ] Course/trial UI and audio subscriptions connect and disconnect correctly
      across activity changes and scene teardown.
- [ ] Focused checks verify affected event delivery and audio mappings; retain
      the current structure wherever a proposed change adds coupling.

## Comments

2026-10-13 — Speculative cleanup, pending evidence of a simpler ownership model.
A single listener alone does not establish that a signal should be removed.
