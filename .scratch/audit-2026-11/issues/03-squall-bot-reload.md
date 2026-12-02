# 03: Let the Squall bot reload

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

`NativeGameServer._maybe_bot_fire` only sends `fire`. Nothing sends `reload` for a bot, so after its first magazine every attempt returns `empty`.

## Acceptance criteria

- [x] A test runs a bot past its first magazine and it fires again after reloading; it failed before the fix.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — `NativeGameServer._maybe_bot_fire` now sends the bot's `reload` command through `CombatAuthority` whenever its rifle's magazine is empty, whether or not a target is near, and holds fire that tick. `CombatAuthority` already does nothing when a reload is under way or the reserve is empty. `native_game_server_test` `_test_bot_reloads_its_rifle` puts the bot and the host well outside the sanctuary and clear of pickups for 6 s. Before the fix: `8 shots from a 8-round magazine, reserve 16`. After it, a probe shows shot 8 at 2592 ms, the reload, shot 9 at 3888 ms, and 14 shots with reserve 8 by 5.7 s. `native_game_server_test` and `bot_strategy_test` pass.

Separate gap, not fixed here: a bot that sails through a weapon cache gets that weapon selected (`_collect_nearby_pickup`), but `_maybe_bot_fire` always fires `zephyr-rifle`. Every shot after that is refused as `weapon-mismatch`, and `reload` refills the selected weapon, not the rifle.

2026-11-23 — Follow-up (lead): agent A found that a bot which sails over a weapon cache gets that weapon selected but kept firing `zephyr-rifle`, so every later shot was refused as `weapon-mismatch` and reloads refilled the wrong weapon. `_maybe_bot_fire` now fires and reloads the selected weapon. `native_game_server_test` runs the bot test for the rifle and for a picked-up Coral Scatter: before, 0 Coral Scatter shots from a 4-round magazine; after, it fires past its first magazine.

2026-11-23 — Review fix (lead): the sim-reviewer showed that the follow-up above let a bot fire a picked-up Coral Scatter (34 m reach) at targets up to 140 m, then sit silent once it was spent, since nothing reselected the rifle. `_bot_weapon` now picks the weapon a bot fires: the one it holds while that has rounds and reaches the target, else the first that does. `native_game_server_test` covers the rifle through a reload, a Scatter through a reload in close, a spent Scatter (falls back to the rifle; before: no shots) and a target beyond the Scatter's reach (before: 4 wasted Scatter shots; now 0, and the rifle fires). The reviewer's cache probe now reads 36 shots, 36 hits: 24 rifle rounds at 100 m, then the 12 Scatter rounds in close. Open for the owner: bots, like humans, are not refilled on respawn, so a bot is silent once both weapons are spent until it crosses an ammo pickup.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): the Fable review showed ammo caches refilled whatever a bot held, so a bot carrying a picked-up Coral Scatter fed it while its rifle stayed empty, and it fell silent once targets were out of the Scatter's reach. An ammo cache now refills a bot's rifle; humans still refill their selected weapon. `native_game_server_test._test_bot_ammo_feeds_its_rifle` failed before (rifle reserve 0) and passes after. Still the owner's call: bots are not refilled on respawn, so a bot that only crosses weapon caches can still run its rifle dry.
