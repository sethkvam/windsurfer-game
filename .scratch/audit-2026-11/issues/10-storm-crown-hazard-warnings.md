# 10: Warn riders of Storm Crown gusts and waves

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The README promises warned gust and wave impacts, but `hazards_snapshot` has no caller and no snapshot or event carries a hazard, so impacts arrive unannounced.

## Acceptance criteria

- [ ] The host's match snapshot carries the active and upcoming hazards with their warning window.
- [ ] The HUD shows a warning before each gust or wave hits, on host and client.
- [ ] A test covers the warning reaching the snapshot before the impact.
- [ ] `validate.sh` passes.

## Comments
