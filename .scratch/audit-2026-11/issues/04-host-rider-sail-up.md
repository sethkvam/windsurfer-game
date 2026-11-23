# 04: Report the host rider's sail state to clients

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Host-simulated riders write `sail_up` in `_write_pose`, but the host's own rider is driven externally (`set_authority_transform`) and never sets it, so clients keep casting its wind shadow while it is wiped out.

## Acceptance criteria

- [ ] The host's own rider's snapshot carries `sail_up = false` while it is wiped out and `true` while sailing, covered by a test that failed before the fix.
- [ ] `validate.sh` passes.

## Comments
