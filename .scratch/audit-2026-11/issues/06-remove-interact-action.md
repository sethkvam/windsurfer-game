# 06: Remove the unread `interact` action

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`interact` is bound (G, pad B), remappable and sent to the host in every input command, but nothing reads it. Removing it frees pad B and bumps the protocol.

## Acceptance criteria

- [x] `interact` is gone from `project.godot`, `InputBindings`, the Controls screen, `LocalInputSource`, `NetworkContract` and the README.
- [x] `PROTOCOL_VERSION` is bumped with a history line, and a saved `input_bindings.json` that still names `interact` loads cleanly.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `interact` is gone from `project.godot` (G, pad B), `InputBindings` (catalog and required list), the Controls screen's COMBAT group, `LocalInputSource` (edge actions and the input command), `NetworkContract` (`INPUT_EDGES`, `INPUT_TYPES`, the sanitizer) and the README's gamepad line. Pad B now has no gameplay binding. It still accepts and cancels in menus, and `InputDirector._is_capture_cancel` keeps pad B as the cancel for a rebind capture, which no default binding now needs.

The same bump (protocol 14) finishes [07](07-warboard-duel-auto-aim.md). Duel input no longer carries `aim_yaw`, since the host aims every duel shot at the opponent. Decision: the sailing `input` command's `aim_yaw` and `aim_pitch` are gone too. Nothing on the host reads them (shots carry their own `direction`), and "the client sends no aim" is true only once they are gone. `WarboardAuthority.handle_duel_input` reads only `sequence`, `delta`, `move` and `fire`, and `NativeGameServer` reads only `INPUT_EDGES` (now `jump`, `signature`), so neither needed a change.

`input_bindings_test` now loads a saved file that still lists `interact` (G and pad B). It loads with its remaps, and the next save leaves `interact` out. The loader reads only catalog actions, so a stale key is skipped. `network_contract_test`, `local_input_source_test` (sampled input and duel input still satisfy the contract), `input_bindings_test`, `input_remap_hud_test`, `input_director_test`, `multiplayer_session_test`, `multiplayer_hud_test`, `combat_authority_test` and `warboard_authority_test` pass. `native_game_server_test` was failing on bot weapon choice while another workstream had its server changes in progress; it sends a stale `"interact": false` and `aim_*` in one input command (line ~479), which the sanitizer now ignores. That file belongs to another workstream.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
