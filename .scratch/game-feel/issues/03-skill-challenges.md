# 03: Add short skill challenges

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-10-03
Source: [Claude's build prioritization thoughts](../../build-prioritization/claude-build-prioritization-thoughts.md#new-ideas)

## What to build

Bite-sized objectives that give players goals after the tutorial, for example
"carve-gybe without dropping off the plane" or "clear 3 gates in a gust."

## Context

These build on systems that already exist or are planned: the course director
and gates, planing state (01), ghost replays (A17), daily seeded conditions and
visible gusts (A19). A fixed seed per challenge makes results comparable, and a
ghost of the best attempt gives something to beat.

## Scope to resolve

- How challenges are defined (data vs. code) and how many to start with.
- Where they are offered: activity selection, a challenge list, or both.
- What the profile stores per challenge (best time, pass/fail, ghost).

## Acceptance criteria

- [ ] Ship a small first set of challenges, each with a clear pass condition
      evaluated from gameplay telemetry.
- [ ] Retain each challenge's best result in the player profile.
- [ ] Reach challenges from the existing activity-selection flow.

## Comments

2026-10-05 — Triage: build after courses as data and daily seeds (A19). Start with three code-defined challenges reached from activity selection, storing the best result per challenge in the profile.
