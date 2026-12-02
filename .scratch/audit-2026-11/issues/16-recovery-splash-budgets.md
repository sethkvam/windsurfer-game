# 16: Keep recovery splash budgets and reduced motion

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`StyleDirector._apply_graphics_budget` runs after `RecoveryFeedback` and resets the recovery particles to the full spray budget, discarding their fractions and the reduced-motion cut.

## Acceptance criteria

- [x] With a StyleDirector present, recovery particle amounts follow `RecoveryFeedback`'s fractions and reduced-motion cut, covered by a test that failed before the fix.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `StyleDirector._apply_graphics_budget` now skips particles whose `presentation_effect` is `recovery_splash`, so `RecoveryFeedback` alone sizes its splashes. Other particles with a `presentation_effect` (board spray, wake foam, rain) keep the StyleDirector budget as before. `recovery_feedback_test` now adds a StyleDirector after `RecoveryFeedback`, as `main.gd` does. Before the fix four checks failed: "Performance caps recovery splash allocation", "the impact crown takes its share of the spray budget, not all of it", "reduced motion lowers recovery particle density and motion" and "reduced motion thins the impact crown too". After the fix all pass, and `presentation_test` passes. A main-scene probe read the splash amounts at each quality: Balanced impact/entry/climb/foam 31/38/27/24, Performance 13/16/11/10, Performance with reduced motion 4/5/4/4, High 58/72/50/45, High with reduced motion 20/24/17/15.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): correction to the comment above. Since 3cbc601 restyles only on visual changes, StyleDirector's full-budget write to board spray made its amount depend on which setting changed last (27 after reduced motion, 96 after the next restyle). Board spray is now skipped like the recovery splashes, since BoardVFX sizes it from the same budget with its reduced-motion cut; the reviewer's probe holds 27, then 50 on High, through volume steps.
