# 09: Keep the Storm Crown zone in open water

State: open
Status: ready-for-agent
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The zone centre drifts to (138, 104), 172 m out, with a 34 m radius, while the reef sits at 169.5 m and bots are clamped to 124.6 m.

## Acceptance criteria

- [ ] A test samples the zone over a full drift period and every point of the zone stays inside the reef and the bots' reach; it failed before the fix.
- [ ] The bridge's zone marker uses `StormCrownAuthority.zone_at` instead of repeating its constants.
- [ ] `validate.sh` passes.

## Comments
