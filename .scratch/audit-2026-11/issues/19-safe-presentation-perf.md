# 19: Skip presentation work that changes nothing

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The selector rebuilds about 130 nodes on every countdown frame; every settings change (each volume step, the V key) restyles the whole scene; equipment wetness rebuilds materials about four times a second; and each world build regenerates a 607 x 607 ocean mesh in GDScript.

## Acceptance criteria

- [x] The selector rebuilds its rows only when the catalog changes.
- [x] A settings change restyles only when a visual setting changed; condition changes update existing materials in place.
- [x] The ocean mesh is built once per process.
- [x] Each change has a before/after number from a repeatable probe.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Ocean mesh (lead): the 607 x 607 grid is now built once per scene tree and kept on the root (a static var outlived the scripts at exit and leaked `kit.gd`/`board_types.gd`, so the cache lives on the root instead). Probe `godot/.godot/probes/world_build_cost.gd`, three WorldBuilder builds in one process: before 155, 139, 134 ms (ocean mesh alone 117, 111, 114 ms); after 144, 24, 24 ms. Water, world and smoke tests pass.

2026-11-23 — Selector, restyle and condition updates. `ActivityHUD.apply_snapshot` rebuilds the rows only when the snapshot's catalog differs from the one shown (the catalog is static, so in practice once). `StyleDirector` restyles on `settings_changed` only when one of the settings a restyle reads changed: art style, graphics quality, reduced motion, time of day, outfit, helmet, skin tone, board and sail livery (`STYLE_SETTINGS`; the kit is left out, since it reshapes the board by transform and needs no restyle). `apply_current_style` and the Daily Circuit time-of-day override still restyle unconditionally, and every restyle still emits `GameEvents.style_applied` (GameHUD listens). A condition step now updates the board, sail-hardware and rider materials in place (`ModelSurfaceMaterial.update_mesh_condition`, the sail shader's `equipment_condition`, and the new `RiderCustomization.update_condition`, which skips skin as styling does). `ModelSurfaceMaterial.update_condition` now updates only materials `create()` made, so an authored material on a mesh no style pass has reached is not darkened cumulatively. `BoardSurfaceMaterial.update_condition`, which restyled the board, is removed.

Probe `godot/.godot/probes/presentation_costs.gd` (main scene, headless, microseconds per call, median of each run, best of three runs because other agents load the CPU):
- Countdown frame (`apply_snapshot`, 180 frames): before 7567 (fastest 3308), plus ~130 queued frees a frame; after 46 (fastest 21).
- One master-volume step (every `settings_changed` listener): before 32183 (fastest 14017); after 244 (fastest 140).
- One condition update (`apply_weather` past the visual step): before 11293 (fastest 7028); after 2081 (fastest 1849). The same tick with no condition step costs 49, so what is left is two walks of the 1533-node scene with role classification (`condition_split.gd`: rider pass 1190, whole pass 1898, bare walk 366).

Tests. Failing first: presentation_test "volume and camera changes leave the styled scene as it is" and "a visible condition step weathers the existing board, sail hardware and rider materials in place" failed; board_surface_material_test and rider_customization_test did not load (no in-place seam). After: those pass, plus "condition updates the existing rider materials in place", "wet gear leaves the selected skin tone alone", "drying returns the board to its styled colour". Also pass: integration_smoke, graphics_fx, model_texture_runtime, activity_hud, recovery_feedback, activity_director, daily_circuit, skill_trial, activity_session, activity_lifecycle, hud_layout, host_handback, connection_lifecycle, profile_director, playtest_director, input_director, wave_runtime.

Note: nothing styles a remote rider's hero model or the foil assembly when it appears. They used to pick up styling by accident at the next settings change or condition step; now they keep their authored materials until a visual setting changes.

2026-11-23 — Closed (lead). The ocean mesh is built once per scene tree, which in the game and in the suite is the whole process (ee3faa2); the selector, restyle and condition parts landed in 2874f1c. Full `godot/scripts/validate.sh` passed at f361f3e.

2026-11-23 — Review fix (lead): the presentation review proved course buoys, gates and reef (styled from the equipment condition) went stale once restyles became visual-only. A condition step now updates them in place too (`CONDITIONED_PROP_ROLES`, meshes and MultiMesh batches); rider meshes stay with `RiderCustomization`, which leaves skin alone. `presentation_test` "a visible condition step weathers course trim in place too" failed before; the reviewer's probe shows the buoy wetting and drying with the board.
