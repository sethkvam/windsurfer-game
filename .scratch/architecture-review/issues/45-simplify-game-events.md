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

## Context and artifacts

[Detailed inventory notes and evidence limits](../review-2026-10-13.md#candidate-7--event-seam-inventory) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#events)

The report named `foil_breached`, `landing_scored`, `course_updated`,
`skill_trial_updated` and `style_applied` as inventory candidates. Recheck its
listener counts across runtime, tests, dynamic string dispatch and scenes.
`WindSurfer._emit_event` currently ignores an unknown name via `has_signal`;
the review did not demonstrate an actual misspelling or lost player event.

Keep the canonical detached telemetry contract and broadcast rider moments.
Compare AudioDirector's manual wiring with `AudioTuning.EVENTS`; use a table
only if it represents real handler arguments and connection lifetime simply.
Record why each proposed direct connection reduces coupling before adopting it.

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

2026-10-13 — Preserved the original event candidates as hypotheses requiring
inventory, with current dispatch evidence and the report linked for context.
