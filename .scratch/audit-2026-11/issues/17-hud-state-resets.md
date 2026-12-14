# 17: Clear stale HUD state between activities

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Several labels keep values from an earlier activity: Exit leaves "Offline" on the selector card, a failed local start leaves its message, laps carry across courses, a Skill trial shows the previous trial's best, and the realism help sits under View, eight rows from its button.

## Acceptance criteria

- [x] After Exit, the activity's card shows no connection label.
- [x] "Could not start the local activity." clears when the next activity starts.
- [x] Lap numbering starts at 1 on each course.
- [x] A Skill trial's countdown shows no best from another trial.
- [x] The realism help renders directly below the Sailing realism button.
- [x] Tests cover the label, lap and best resets; `validate.sh` passes.

## Comments
2026-11-23 — Five resets, each with a test that failed first except the help placement:
- Card labels: `ActivityDirector` now routes every card message through `_set_connection_message`. One card carries the last message, and a message for another card clears it there. A bare "Offline" (the bridge's `go_offline`, sent by Exit and by a cancelled setup) clears the card instead of labelling it. Starting an activity, solo or multiplayer, clears the last attempt's message, and the failed local start now records its card, so "Could not start the local activity." goes when the next activity starts. Lines 234–235 re-set a failure reason after `exit_to_selection`, which the first branch had already set, so they are gone. `activity_director_test` before the fix: "after Exit the course card shows no connection label" and the gale-run/storm-crown/warboard cards showing "(Offline)" all failed, as did "the failed start's message clears when the next activity starts" (a stand-in bridge whose `start_solo_activity` returns false). After the fix all pass, plus "canceling connection setup returns to activities with no connection label" and "a refused connection returns to activities with its reason on the card".
- Laps: `CourseDirector.configure` resets `lap_number` to 1, and so does `set_activity_enabled(false)`. Decision: the second covers a rematch, or re-entering the same course, which otherwise showed "Cross Gate 1 to start Lap 2". R (`run_reset`) still keeps the numbering within an activity. `course_director_test`'s "another course numbers its laps from one" and "the next activity on the same course numbers its laps from one" failed before and pass after.
- Skill trial best: `SkillTrialPanel.set_activity_context` clears the best label with the status, timer and bar; the attempt's first update shows this trial's best. `skill_trial_test` started the pump-to-plane trial after the carve gybes: its countdown showed "BEST  14.2 KN" before the fix and nothing after.
- Realism help: it is now added straight after the Sailing realism button. A probe of the Settings column found it at row 16 under View, with the button at row 6. It is now at row 7, directly under Sailing realism. No test, since only the row order changed.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
