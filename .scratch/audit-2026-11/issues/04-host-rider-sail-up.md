# 04: Report the host rider's sail state to clients

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Host-simulated riders write `sail_up` in `_write_pose`, but the host's own rider is driven externally (`set_authority_transform`) and never sets it, so clients keep casting its wind shadow while it is wiped out.

## Acceptance criteria

- [x] The host's own rider's snapshot carries `sail_up = false` while it is wiped out and `true` while sailing, covered by a test that failed before the fix.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `NativeGameServer.set_authority_transform` takes a fifth argument, `sail_up: bool = true`, and writes it to `player.sail_up`, the same field `_write_pose` sets for riders the host simulates. `NetworkGameplayBridge._physics_process` passes `not _player.is_wiped_out`. The default keeps callers that only place the host (tests) unchanged, and the snapshot field and wire format are unchanged. `host_handback_test` `_test_host_rider_reports_its_sail` runs the real game in a solo Storm Crown (the same bridge path an online host takes) and reads the room snapshot of the host's rider while sailing and after `sim.begin_wipeout`. Before the fix both checks failed with `sail_up` `<null>`, which clients read as up. Now `host_handback_test`, `native_game_server_test`, `match_phase_test`, `event_items_on_swell_test`, `activity_director_test`, `connection_lifecycle_test`, `integration_smoke_test` and `pause_test` pass.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
