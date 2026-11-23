# 13: Enter photo mode only during play

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`photo_mode` and `ui_right` share pad button 14 (D-pad right), so D-pad right on a menu with no control to the right enters photo mode.

## Acceptance criteria

- [ ] Photo mode opens only while an activity is in play and no menu holds focus, covered by a test that failed before the fix.
- [ ] D-pad right still opens photo mode during offline play.
- [ ] `validate.sh` passes.

## Comments
