# 44: Centralize personal records and time formatting

State: closed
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

- [x] One owner defines best-result comparison per metric, preserving whether
      lower time or higher score wins and how ties and invalid results behave.
- [x] Course, Daily Circuit and Skill trial identities retain separate records;
      a ghost stays associated with its corresponding best lap.
- [x] Existing saved records survive loading and subsequent updates.
- [x] Result screens, course panels and profile views share time formatting,
      with explicit precision and empty-record behavior.
- [x] Focused headless tests cover improvement, tie, worse result, record
      separation and save/load compatibility.

## Comments

2026-10-13 — Proposal for triage. Keep metric differences explicit and retain
PlayerProfile as the persistence boundary.

2026-10-13 — Added metric semantics, profile side effects and existing regression
starting points to the linked handoff; retained the original visual proposal.

2026-10-14 — Implemented the focused refactor on `centralize-personal-records`.
`git merge --ff-only main` reported `Already up to date.` (The first sandboxed
attempt could not write `ORIG_HEAD.lock`; the approved retry succeeded.)

- Added `godot/core/personal_records.gd`, a stateless, preloaded `RefCounted`
  helper with `is_valid_result(result)`,
  `is_better(result, previous, higher_is_better = false)`,
  `format_seconds(seconds)` and
  `format_lap_time(seconds)`.
- CourseDirector, PlayerProfile, SkillTrialDirector and GhostDirector share the
  comparison. ActivityDirector's existing no-profile cache uses the helper through
  `SkillTrialDirector.is_better`; its ownership and identities stay unchanged.
  `SkillTrialDirector.higher_is_better(trial_id)` reads the declared metric for
  both runtime comparison and ProfileDirector's persistence adapter.
- Deleted the four replaced time formatters. Gate/lap toasts and Skill trial
  clocks now preload the helper directly instead of depending on CoursePanel.
- PlayerProfile retains the schema-v1 JSON shape, validation, challenge rewards,
  seven-day Daily retention per course, and save/load boundary. Course/Daily keys
  remain in `course_best_seconds`; trial keys remain in `skill_trial_bests`.
  Ghost paths, retention and stale-record checks retain their existing behavior.

Comparison semantics (preserved rather than normalized): lower time wins;
higher exit speed wins. Positive-best ties never replace the record or ghost;
comparisons use strict `<`/`>` without an approximate tie tolerance. A previous
best `<= 0` means no record. Persistence rejects empty identities, zero,
negative, NaN and either infinity without advancing challenges. Live course
completion and `SkillTrialDirector.is_better` historically compare unchecked
inputs: any first result wins when the previous best is nonpositive; with an
existing positive best, ordinary float comparisons apply (NaN never wins,
negative time can win, infinite speed can win). The helper deliberately keeps
validation separate to preserve that difference. Fixing those unchecked paths
would be a behavior change. `observe_lap` still advances the lap challenge on a
valid tie/worse lap and reports that change; after completion its original
`is_equal_approx` notification/return check remains, even though best replacement
is strict. Freestyle integer maxima and challenge logic remain unchanged.

Formatter inventory, before -> after (minute carry unified after review):

- ActivityController course/Daily result summaries: `%.2f s` -> shared
  `format_seconds`; no empty-record placeholder, invalid observations ignored,
  finite zero still displays `0.00 s`.
- CoursePanel running clock/best: nonnegative `%02d:%05.2f`, rounding the seconds
  remainder -> shared `format_lap_time` with total-centisecond rounding and
  minute carry. Inactive clock and absent/nonpositive best still show `--:--.--`.
- Gate/lap EventToast and SkillTrialPanel elapsed/limit clocks: CoursePanel's
  formatter -> the same shared lap formatter with minute carry. Zero remains
  `00:00.00`; no new missing-value placeholder.
- ProfileDirector Daily selector note: `%02d:%05.2f` -> shared lap
  formatter with minute carry. No record still yields an empty note; prefix
  remains `Today's best`.
- ProfileHUD course progress: rounded total centiseconds `%02d:%02d.%02d` ->
  `format_lap_time(seconds)`. Empty text remains
  `No course time recorded yet.`; a supplied zero still displays `00:00.00`.
- Skill trial scores/results/selector notes: exit speed remains `%.1f kn`
  using the existing m/s-to-knots constant; time remains `%.2f s`, now through
  `format_seconds`. Selector `Not passed yet` and runtime `not passed yet`
  retain their capitalization. The trial's definition still chooses its metric.

All lap clocks now round total centiseconds and carry into minutes:
`59.999` seconds displays `01:00.00` on CoursePanel, toasts, trial clocks,
Daily notes and ProfileHUD. The shared formatter clamps negative times to zero.
API usage was checked against the installed Godot 4.7.2 and official
[4.7 format-string guidance](https://docs.godotengine.org/en/4.7/tutorials/scripting/gdscript/gdscript_format_string.html)
and [GlobalScope reference](https://docs.godotengine.org/en/4.7/classes/class_@globalscope.html).

Verification commands (each timed with `/usr/bin/time -p`; paths are absolute):

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --import
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --script res://tests/run_tests.gd -- personal_records_test course_director_test player_profile_test profile_director_test daily_circuit_test ghost_replay_test skill_trial_test activity_controller_test activity_director_test profile_hud_test
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --script res://tests/run_tests.gd
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --quit-after 30
git diff --check
```

- Import: exit 0, 5.82s; no script/parse errors. Sandbox diagnostics include a
  denied Mono editor messaging socket and denied editor-settings write.
- First targeted run: exit 1, 9.22s; nine suites passed, while the new helper
  test failed to parse an inferred boolean. Added an explicit `bool` annotation.
- Final targeted run: exit 0, all 10 suites passed, 9.31s wall (9.0s runner).
- Full suite: exit 0, all 75 suites passed, 83.27s wall (83.0s runner).
- Main-scene smoke: exit 0, 1.20s; no `SCRIPT ERROR` or `Parse Error`.
- `git diff --check`: passed. New coverage includes strict metric ordering,
  ties/worse/invalid inputs, challenge-return semantics, literal existing
  schema-v1 records followed by update/save/reload, namespace separation,
  profile-free trial bests, formatting boundaries and tied-ghost pose retention.
  Existing Daily retention and per-record ghost tests also passed.
- Runtime logs include sandbox-denied user-log writes and a macOS CA lookup
  diagnostic. Full-suite shutdown additionally reports 200 leaked ObjectDB
  instances, 13 resources still in use and VariantPools pages in use. No script
  errors occurred; these diagnostics are reported without asserting a baseline.

Raw command output is in `/tmp/windfall-44-import.log`,
`/tmp/windfall-44-targeted.log` (initial failure),
`/tmp/windfall-44-targeted-final.log`, `/tmp/windfall-44-full.log` and
`/tmp/windfall-44-smoke.log`. Validation time across all five runs: 108.82s
(1m 48.82s), including the corrected initial failure. No push or PR requested.

2026-10-14 — Review follow-up: Claude identified the previous `00:60.00`
display as a bug and approved one lap formatter with total-centisecond rounding
and minute carry. Removed the rounding flag and updated ProfileHUD callers.
The focused formatter assertions cover `59.999` -> `01:00.00`, negative time
-> `00:00.00`, and `92.34` -> `01:32.34`. Issue State and Status stay unchanged.

Follow-up verification (bare commands, Godot 4.7.2):

```sh
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --script res://tests/run_tests.gd -- personal_records_test profile_hud_test course_director_test skill_trial_test daily_circuit_test activity_controller_test
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --audio-driver Dummy --fixed-fps 60 --path /Users/kvams/.t3/worktrees/windsurfer-game/t3-65893fb5/godot --script res://tests/run_tests.gd
```

- Focused: exit 0, all 6 suites passed in 7.9s (runner-reported).
- Full: exit 0, all 75 suites passed in 81.6s (runner-reported).
- Total test runtime: 89.5s (1m 29.5s, runner-reported).
- Search found no remaining two-argument lap formatter calls or tests expecting
  `00:60.00`. `git diff --check` passed.
- Both runs report user-log write failures and a macOS CA lookup diagnostic.
  Full-suite shutdown reports 200 leaked ObjectDB instances, 13 resources still
  in use and VariantPools pages in use. Both commands completed successfully.

2026-10-15 — Closed: merged to main in PR #39 (`0d5857d`, with the minute-carry follow-up `82c932c`; merge `a905f0b`). Every acceptance criterion is covered by the 2026-10-14 implementation and review notes above.
