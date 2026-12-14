# 05: Reject wrong-typed values at the network and save boundaries

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The host sanitizers (`network/network_contract.gd`, `physics/kit.gd`) and the profile loader (`core/player_profile.gd`) call `int()`, `float()` and `bool()` on untyped values. A wrong type should be a clean denial or a recovered default, not a script error.

## Acceptance criteria

- [x] A test sends commands whose fields have the wrong type (array, dictionary, string, null) and each is denied with no script error; it failed before the fix.
- [x] A test loads a profile whose values have the wrong type; it falls back to defaults and keeps a `.rejected` copy, with no script error.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Each boundary module now checks a value's type before converting it, with one small helper per module:

- `NetworkContract._well_typed(data, types)` checks every field it is given that is present. `INPUT_TYPES` names the type of each `input` field; hello `protocol`, fire `sequence`/`client_time_ms`, duel `sequence`/`delta`/`fire`/`aim_yaw` and the snapshot's `schema_version`/`tick`/`server_time_ms` are checked inline. A field of the wrong type denies the command (a float field also takes an int). Absent fields keep their defaults. The old "kit must be a dictionary" check is now part of `INPUT_TYPES`.
- `Kit._choice` reads a choice only when it is a number. `from_dict` falls back to the default and `unknown_choice` reports the key.
- `PlayerProfile._typed(value, fallback)` keeps a value only when it has its default's type (any number stands in for a number). Otherwise it uses the default and sets `_fell_back`, and `load()` then keeps the file aside as `.rejected` (the same path an unreadable profile takes) before the next save. Decision: only the wrong-typed values fall back. The rest of the profile (records, unlocks, other settings) still loads, so one hand-edited value does not cost a player their progress, and the original file is kept.
- `WeatherContract.sanitize_condition` uses the module's existing `_bounded_number`.
- `InputBindings._is_number` guards the bindings file's `schema_version` and each event's numeric fields (`String()` on the event type is now `str()`). A wrong type rejects the file to the defaults and keeps `.rejected`, as for any unreadable file. This file is a save boundary too.

Before the fix the suite runner failed all four tests on script errors: `network_contract.gd:222 Nonexistent 'int' constructor` (`network_contract_test`), `player_profile.gd:321` (`player_profile_test`), `weather_contract.gd:87 Nonexistent 'float' constructor` (`weather_condition_test`), and `input_bindings.gd:252` and `:430 Nonexistent 'String' constructor` (`input_bindings_test`). After it, all four pass, along with `local_input_source_test`, `native_game_server_test`, `multiplayer_session_test`, `combat_authority_test`, `match_phase_test`, `multiplayer_hud_test`, `pause_test`, `test_wind_surfer` and `warboard_authority_test`. String values such as `"1"` used to convert silently (`int("1") == 1`); they are now denied as well.

Still open, outside this workstream: `world/equipment_condition.gd:161` and `:171` call `int()` on the save's `schema_version` before validating it, so an equipment save with `"schema_version": [1]` still raises a script error. Its four condition values are already type-checked by `_is_valid_condition`.

2026-11-23 — Follow-up (lead): agent E found that `EquipmentCondition.load` still called `int()` on the save's `schema_version` (top level and condition) before checking its type. A new `_is_schema` reads it type-safely. `weather_condition_test` writes saves whose schema is an array, dictionary, string and null: before, a script error at `equipment_condition.gd:161`; after, each is rejected cleanly.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): the Fable review proved that a snapshot the contract accepted could still raise client script errors through nested player fields (`last_processed_input` in `LocalInputSource`, `transform.yaw` in `RemoteRider`). `snapshot_is_valid` now checks every player's field types (`PLAYER_TYPES`, `PLAYER_PART_TYPES`, weapon ammo and reserve), numbers as int or float, so clients read only well-typed players. `network_contract_test`: 46 nested wrong-type checks failed before, all pass after; the reviewer's probe now reads "contract says valid: false". Correction to the comment above: protocol 14 later dropped the duel `aim_yaw` field, so it is no longer among the checked fields.
