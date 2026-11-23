# 15: Stop HUD panels overlapping

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

From geometry: the combat HUD (top right, layer 24) sits on the wind compass panel (top right, layer 20), and the playtest recording strip covers the tutorial card's Skip button.

## Acceptance criteria

- [x] A layout check builds the HUD headless, opens each combination that can show at once, and asserts no two visible panels intersect; it failed before the fix.
- [x] A rendered capture confirms the result.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Layout check (lead): new `tests/hud_layout_test.gd` drives the real game through Gale Run countdown and play, a first-session playtest with the tutorial card, and hosted Freeride, and fails when any two visible top-level panels intersect. Before the fix it reported CombatHUD on WindCompassPanel (both states), EventToast on ActivityCountdown, and TutorialPanel under PlaytestRecording. Fix: CombatHUD sits in the right column with its bottom edge fixed just above the freestyle card (it grows upward, clear of the compass, whose height follows its content); the playtest strip moves above the tutorial card; the toast moves 14 px up off the countdown. Rendered captures of all three states (windowed probe) show every panel clear. `hud_layout_test multiplayer_hud_test activity_hud_test playtest_director_test tutorial_controller_test` pass.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): the presentation review proved the moved playtest strip covered the Gale Run and Storm Crown rows on the selector, where a playtest stays on. The strip is now placed by phase: above the tutorial card in countdown and play; in the left margin (x 24-336, wrapping and growing upward) on the selector and results. `hud_layout_test` adds "selector during a playtest", which failed before; rendered captures of both phases show every panel clear.
