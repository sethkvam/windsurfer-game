# 10: Warn riders of Storm Crown gusts and waves

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The README promises warned gust and wave impacts, but `hazards_snapshot` has no caller and no snapshot or event carries a hazard, so impacts arrive unannounced.

## Acceptance criteria

- [x] Host and clients know each upcoming gust and wave and its warning window from the match snapshot, with no new protocol fields.
- [x] The HUD shows a warning before each gust or wave hits, on host and client.
- [x] A test covers the warning reaching the snapshot before the impact.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Design note (lead). The owner chose "send them in the snapshot". Hazard timing and direction are a pure function of the match's `started_at_ms` (`StormCrownAuthority.hazards_at`), which every snapshot already carries with `server_time_ms`, and the zone marker is already drawn this way. So each peer derives the warnings from the snapshot it has; sending them again would add a protocol bump and bandwidth for no new information.

2026-11-23 — Implemented as designed. `MultiplayerHUD` gains a `StormWarning` line in the combat panel (amber, hidden while calm). On every snapshot it runs `StormCrownAuthority.hazards_at(match.started_at_ms, server_time_ms)` during an active Storm Crown round and shows `GUST IN 0.6 s` / `WAVE IN 1.1 s` through each warning window (1.0 s for gusts, 1.2 s for waves), `GUST HITS` in the last 80 ms, one line per hazard when both coincide. Host, solo and client HUDs all take snapshots through `apply_snapshot`, so all three warn; no protocol field was added. Removed the uncalled `hazards_snapshot`.

Evidence: `multiplayer_hud_test` `_test_storm_warnings` feeds the HUD snapshots from a real `NativeGameServer` Storm Crown round: none at 2 s (calm), `GUST IN 0.6 s` 0.6 s before the first gust, the wave alone 1 s before the first wave. Before the change it failed with `the combat HUD has a Storm Crown warning line`; after, it passes. `hud_layout_test` adds the two-line state (gust and wave both 0.5 s out at 14.5 s) and the combat panel stays clear of the other panels. A probe in the real game (solo Storm Crown, main scene) logged the warning against the host clock: `GUST IN 1.0 s` from 4020 ms counting down to `GUST HITS` at 4922 ms, cleared at 5018 ms; `WAVE IN 1.2 s` from 6323 ms to `WAVE HITS` at 7420 ms; both lines from 14015 ms to 14934 ms. A windowed capture shows the amber line under SCORE in the combat panel.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
