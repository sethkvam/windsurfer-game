# 10: Warn riders of Storm Crown gusts and waves

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The README promises warned gust and wave impacts, but `hazards_snapshot` has no caller and no snapshot or event carries a hazard, so impacts arrive unannounced.

## Acceptance criteria

- [ ] Host and clients know each upcoming gust and wave and its warning window from the match snapshot, with no new protocol fields.
- [ ] The HUD shows a warning before each gust or wave hits, on host and client.
- [ ] A test covers the warning reaching the snapshot before the impact.
- [ ] `validate.sh` passes.

## Comments

2026-11-23 — Design note (lead). The owner chose "send them in the snapshot". Hazard timing and direction are a pure function of the match's `started_at_ms` (`StormCrownAuthority.hazards_at`), which every snapshot already carries with `server_time_ms`, and the zone marker is already drawn this way. So each peer derives the warnings from the snapshot it has; sending them again would add a protocol bump and bandwidth for no new information.
