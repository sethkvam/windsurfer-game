# 17: Clear stale HUD state between activities

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Several labels keep values from an earlier activity: Exit leaves "Offline" on the selector card, a failed local start leaves its message, laps carry across courses, a Skill trial shows the previous trial's best, and the realism help sits under View, eight rows from its button.

## Acceptance criteria

- [ ] After Exit, the activity's card shows no connection label.
- [ ] "Could not start the local activity." clears when the next activity starts.
- [ ] Lap numbering starts at 1 on each course.
- [ ] A Skill trial's countdown shows no best from another trial.
- [ ] The realism help renders directly below the Sailing realism button.
- [ ] Tests cover the label, lap and best resets; `validate.sh` passes.

## Comments
