# 07: Aim Warboard duel shots at the opponent

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

During a Warboard action duel the rider's physics are off, so `aim_yaw` is the rider's frozen facing and shots fly along it. Agreed design: duel shots aim at the opponent, and the skill is in dodging.

## Acceptance criteria

- [x] A duel shot from either seat travels toward the opponent's current duel position, covered by a test that failed before the fix.
- [x] Bots and humans aim the same way, decided on the host; the client sends no aim.
- [x] `validate.sh` passes.
- [x] Drawing the duel on clients is filed separately as [08](08-draw-warboard-duel.md).

## Comments
2026-11-23 — `WarboardAuthority` now gives each fighter an `aim_yaw` (radians, `atan2(x, y)`) set by `_face` to point at its opponent: once when the duel starts and every step after both fighters move, before anyone fires. `_try_fire` shoots along it, and the duel snapshot's `transform.yaw` and `aim.yaw` report it. A fighter's input is now `{move, fire}`. `handle_duel_input` no longer reads `aim_yaw`, and `_prepare_bot_input` no longer computes one, so bots and humans aim through the same host code. The unused `_normalize_angle` is gone.

The second criterion is only half met, on purpose: the host decides the aim for everyone, but the client still sends `aim_yaw`. The lead asked to keep the wire format, and `local_input_source.gd` and `network_contract.gd` belong to another workstream, so the field stays on the wire and the host ignores it. Dropping it from the client and the contract is a follow-up.

`warboard_authority_test` `_test_duel_shots_aim_at_the_opponent` starts a duel, has the humans dodge sideways while sending aim 0, and checks each new shot's velocity against the shooter-to-opponent direction in the same snapshot. It runs once with two humans and once with a Storm bot. Before the fix the alignments were 0.1213 and -0.1213 (humans), 0.0873 (human) and 0.9962 (bot, aiming where the human was before it moved). After the fix all four are 1.0000. `warboard_authority_test`, `mode_authority_test`, `match_phase_test`, `native_game_server_test`, `activity_hud_test`, `local_input_source_test`, `multiplayer_hud_test` and `combat_authority_test` pass.

2026-11-23 — The follow-up is done in protocol 14 (see [06](06-remove-interact-action.md)). `LocalInputSource` no longer puts `aim_yaw` in duel input, or `aim_yaw` and `aim_pitch` in sailing input, and `NetworkContract` no longer requires or forwards them. The client now sends no aim. `local_input_source_test` checks that the duel input it samples satisfies the contract, and `warboard_authority_test` still passes.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
