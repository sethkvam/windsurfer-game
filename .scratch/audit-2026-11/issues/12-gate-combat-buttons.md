# 12: Gate shared gamepad buttons by activity

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Pad Y is both `reset_board` and `cycle_weapon`, and pad X is both `trick_signature` and `combat_reload`. Nothing gates reset, so cycling weapons in Gale Run or Storm Crown sends the rider back to spawn. Agreed design: in combat activities Y and X are combat-only.

## Acceptance criteria

- [x] In a combat activity, pressing the shared buttons cycles or reloads and neither resets the board nor fires the signature, covered by a test that failed before the fix.
- [x] Outside combat, Y still resets and X still fires the signature.
- [x] The README's gamepad paragraph describes the gating.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — This implements the lead's rule: while combat is live for the local player, a press that also fires a combat action counts only as the combat action. The gate works per press, not per action.

- `RiderIntent.COMBAT_SHARED` pairs `reset_board` with `cycle_weapon` and `trick_signature` with `combat_reload`. These are the only gameplay actions that share a default binding (a probe over every InputMap event found just pad Y and pad X), and `InputBindings` refuses remaps that would create new overlaps. `RiderIntent.just_pressed(action, combat_live)` drops a press of `action` when combat is live and the paired combat action was just pressed too. `sample_local_input(combat_live)` uses it for `reset` and `signature`.
- `LocalInputSource` decides combat is live when it is active and `NetworkContract.phase_policy(mode, phase).combat` holds for the snapshot it applies. It sets `WindSurfer.combat_live` on its rider, and every `set_active` call clears it until the next snapshot. `WindSurfer` passes the flag to `sample_local_input`. The signature that `LocalInputSource` sends uses the same `just_pressed`.
- So in Gale Run, Storm Crown and online free sailing, pad Y cycles weapons without a reset and pad X reloads without the signature. Keyboard R and F, and any remap that gives reset or the signature its own button, still work. During a countdown or results, and once the session closes, Y resets and X fires the signature again. One edge case: pressing R and Tab in the same physics tick counts only as the cycle.

`local_input_source_test` `_test_shared_buttons_follow_combat` drives a real `WindSurfer` and the source with `Input.parse_input_event` joypad and key events. Before the fix: `in Gale Run pad Y cycles the weapon without resetting the board (reset true, sent ["input", "select-weapon"])` and `in Gale Run pad X reloads without the signature (signature true, sent ["input", "reload"])` failed. Keyboard R in combat, pad X during the countdown and pad Y after the session closed already passed. After the fix all pass, with and without `--fixed-fps 60`. Godot applies queued input once per frame, so the test waits for a frame boundary before the physics tick that reads a press. `rider_intent_test`, `test_wind_surfer`, `host_handback_test`, `connection_lifecycle_test`, `activity_session_test`, `activity_director_test`, `input_director_test` and `first_person_test` pass.

The probe ran in the real game (`main.tscn`, solo Gale Run through `NetworkGameplayBridge`). Once the race went live (3.0 s), `combat_live` was true. Pad Y changed the room's weapon from `zephyr-rifle` to `coral-scatter`, and the rider stayed 40.1 m from spawn. After `go_offline()`, `combat_live` was false and pad Y reset the rider (0.2 m from spawn).

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
