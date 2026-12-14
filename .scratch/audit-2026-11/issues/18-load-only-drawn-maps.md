# 18: Load only the texture maps the shaders draw

State: closed
Category: enhancement
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

Board, rider and sail materials fetch all five maps of their hero atlas but sample only `condition`, so most of the style texture pack is loaded and never drawn. Agreed: stop loading the unused maps; keep the assets and generator.

## Acceptance criteria

- [x] Styling the scene loads only maps a shader samples, measured as the number of textures in `ModelTextureLibrary`'s cache before and after.
- [x] The sail shader's unused texture uniforms and the assertions that only checked their names are removed.
- [x] The look is unchanged in a rendered capture.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — Only the sail canopy shader samples a hero map, and only `condition`. Board, rider and sail-hardware materials are StandardMaterial3D, which cannot sample a condition mask: `ModelSurfaceMaterial` stored it as `model_condition_texture` metadata that nothing read (condition shifts colour and roughness uniformly). So those load no hero maps now, and course trim and reef (also StandardMaterial3D) load the four maps they draw, not `condition`. `ModelTextureLibrary.get_pack` takes the map names to load (all five by default, so the asset contract test is unchanged). Removed `condition_only_pack`, the condition metadata, `BoardSurfaceMaterial.apply_texture_pack` and `RiderCustomization.apply_texture_pack_to_root` (they took a hero pack they no longer use), the rider's unread `texture_availability` diagnostic, and the sail shader's basecolor/normal/orm/customization samplers, their `has_*` flags and `normal_strength`. PNGs and the Blender generator are unchanged.

Evidence. Probe `godot/.godot/probes/texture_cache_count.gd` (main scene, cache cleared before each line):
- Before: Coastal Ink Balanced 25 textures, 14.0 MB imported; High 25 textures, 56.0 MB.
- After: Coastal Ink Balanced 9 textures, 2.3 MB; High 9 textures, 9.3 MB (`hero_sail_condition` plus four course-trim and four reef maps).

Look: `godot/.godot/probes/hero_look_capture.gd` (windowed, `--fixed-fps 60 --windowed --resolution 1280x800`, close view of rider, board and sail with worn, wet gear so the sail's condition mask shows). Baseline from a copy of the tree with the six runtime files at HEAD, against this change: `image_diff.gd` reports 0 of 5378022 pixels differ (largest 0/255). Two baseline runs were also pixel-identical to each other. Tests: graphics_fx, model_texture_runtime, model_texture_asset, presentation, board_surface_material, rider_customization, integration_smoke pass; sail_window_render_test reports 0 GPU failures.

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at f361f3e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.

2026-11-23 — Review fix (lead): the README still said High loads 2048 px hero textures. It now says High adds the 2048 px sail condition mask and 1024 px course/reef maps, and that only maps a shader samples are loaded.
