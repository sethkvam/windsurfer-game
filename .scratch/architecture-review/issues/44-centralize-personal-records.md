# 44: Centralize personal records and time formatting

State: open
Status: needs-triage
Category: enhancement
Created: 2026-10-13
Source: Architecture review, 2026-10-13, candidate 6 (Worth exploring)

## Problem and proposal

The review found personal-best decisions spread across course, profile and
activity code, and multiple lap-time formatters. Introduce a small shared
records module keyed by record identity, persisting through the existing profile.

Inspect `godot/gameplay/course_director.gd`, `profile_director.gd`,
`activity_director.gd`, `godot/core/player_profile.gd`,
`godot/ui/activity_controller.gd`, `hud/course_panel.gd` and `profile_hud.gd`.

## Acceptance criteria

- [ ] One owner defines best-result comparison per metric, preserving whether
      lower time or higher score wins and how ties and invalid results behave.
- [ ] Course, Daily Circuit and Skill trial identities retain separate records;
      a ghost stays associated with its corresponding best lap.
- [ ] Existing saved records survive loading and subsequent updates.
- [ ] Result screens, course panels and profile views share time formatting,
      with explicit precision and empty-record behavior.
- [ ] Focused headless tests cover improvement, tie, worse result, record
      separation and save/load compatibility.

## Comments

2026-10-13 — Proposal for triage. Keep metric differences explicit and retain
PlayerProfile as the persistence boundary.
