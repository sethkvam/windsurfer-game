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

## Context and artifacts

[Detailed comparison, formatting and persistence notes](../review-2026-10-13.md#candidate-6--records-and-formatting) ·
[Original before/after diagram](../artifacts/2026-10-13/architecture-review.html#records)

`SkillTrialDirector.is_better` and `format_score` already distinguish exit speed
(higher wins, displayed in knots) from time (lower wins, displayed in seconds).
`ActivityDirector._session_trial_bests` preserves results without a profile;
`ProfileDirector._restore_course_best` restores the live course record.
Four lap-time formatters live in ActivityController, the course panel,
ProfileDirector and ProfileHUD.

Preserve the meaningful metric and label differences. `PlayerProfile.observe_lap`
also advances a challenge, so its return value is not simply “new personal best.”
Keep challenge progress, Daily retention, save compatibility and best-lap ghost
association while consolidating comparison and formatting policy.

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

2026-10-13 — Added metric semantics, profile side effects and existing regression
starting points to the linked handoff; retained the original visual proposal.
