# 16: Keep recovery splash budgets and reduced motion

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`StyleDirector._apply_graphics_budget` runs after `RecoveryFeedback` and resets the recovery particles to the full spray budget, discarding their fractions and the reduced-motion cut.

## Acceptance criteria

- [ ] With a StyleDirector present, recovery particle amounts follow `RecoveryFeedback`'s fractions and reduced-motion cut, covered by a test that failed before the fix.
- [ ] `validate.sh` passes.

## Comments
