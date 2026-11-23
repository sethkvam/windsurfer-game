# 11: Treat a rail fall as a fall, not a new air

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

An unclean rail exit clears `intentional_air` but keeps `_dry_time`, so one tick later the rider counts as launched: a new trick opens and the splash can score a clean landing.

## Acceptance criteria

- [ ] A test drops a rider off a rail by losing balance: no air or trick opens before the board touches water, and no clean landing scores; it failed before the fix.
- [ ] A clean pop off a rail still carries the air and the trick chain.
- [ ] `validate.sh` passes, including `trick_trial.gd` and the rig input replay.

## Comments
