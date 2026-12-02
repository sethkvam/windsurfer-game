# 23: Tidy the tracker

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

A38 and playtest 04 lack the `## Comments` heading the tracker rules require, and A42 and A43 have sat at `needs-triage` since 2026-10-13.

## Acceptance criteria

- [x] A38 and playtest 04 have a `## Comments` heading, and Playtest Studio still parses playtest 04.
- [x] A42 and A43 carry a triage decision with a dated comment.
- [x] `tools/tracker.sh check` passes.

## Comments

2026-11-23 — Closed. Added `## Comments` to A38 and playtest 04; Playtest Studio's parser reads playtest 04 as 16 steps, the same as main's copy. Triaged A42 as needs-info (blocked on playtest 01 section 3) and A43 as ready-for-agent, each with a dated comment. `tools/tracker.sh check` passes. Also added `tools/tracker.sh open <slug>` and `tools/tracker.sh burndown`.
