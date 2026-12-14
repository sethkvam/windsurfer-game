# 13: Enter photo mode only during play

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`photo_mode` and `ui_right` share pad button 14 (D-pad right), so D-pad right on a menu with no control to the right enters photo mode.

## Acceptance criteria

- [x] Photo mode opens only while an activity is in play and no menu holds focus, covered by a test that failed before the fix.
- [x] D-pad right still opens photo mode during offline play.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `PhotoMode.can_enter` now refuses while any control holds GUI focus. A focused control means the press was menu navigation: the viewport leaves `ui_right` unhandled when the control has no neighbour to its right, and the same press is `photo_mode`. The "in play" half was already held by the pause: offline, the activity's selection, countdown and results screens all hold `Pause.ACTIVITY`, and online is refused separately. `photo_mode_test` pushes a real D-pad-right joypad event through the viewport: with a focused button it failed before the fix ("D-pad right on a focused menu control does not open photo mode") and passes after; with no focus the same press opens photo mode. A main-scene probe started Freeride from the selector with pad A: in play the focus owner was `<none>`, and D-pad right opened photo mode and closed it again. Decision: H follows the same rule, so it also does nothing while a menu control holds focus.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): the presentation review proved that a clicked tutorial button (FOCUS_ALL) kept focus, so H and D-pad right did nothing for the rest of the first ride. The focus guard now applies only to a joypad press, the one that can be menu navigation (D-pad right is also `ui_right`); H works with a clicked button focused. `photo_mode_test` "H opens photo mode while a clicked button holds focus" failed before and passes; the reviewer's probe now opens photo mode after Show technique.
