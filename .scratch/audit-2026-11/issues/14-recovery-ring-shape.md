# 14: Draw the recovery water ring as a ring

State: closed
Category: bug
Created: 2026-11-23
Source: whole-project audit, decisions agreed with the owner on 2026-11-11

## What to build

The ring shader's `smoothstep` edge pairs are reversed, so it draws a filled disc out to radius 0.72.

## Acceptance criteria

- [x] The ring's alpha is zero at the centre and peaks in a band near the rim, checked by evaluating the shader's falloff at sample radii.
- [x] `validate.sh` passes.

## Comments
2026-11-23 — The ring's falloff is now `smoothstep(0.72, 0.87, radius) * (1.0 - smoothstep(0.86, 1.02, radius))`: it rises across 0.72–0.87 and falls across 0.86–1.02. A probe evaluating both formulas with GLSL's clamped smoothstep gave, at radius 0 / 0.5 / 0.72 / 0.78 / 0.865 / 0.95 / 1.02: old 1.000 / 1.000 / 1.000 / 0.648 / 0.003 / 0.000 / 0.000 (a filled disc), new 0.000 / 0.000 / 0.000 / 0.352 / 0.994 / 0.407 / 0.000. A windowed render of `RecoveryWaterRing` from above (white, `ring_alpha` 1, on black, Compatibility renderer on Apple M3 Pro) sampled brightness at radius 0 / 0.5 / 0.78 / 0.86 / 0.95 / 1.0: old 1.000 / 1.000 / 0.647 / 0.012 / 0.000 / 0.000, new 0.000 / 0.000 / 0.353 / 0.988 / 0.424 / 0.000, so the GPU draws the probe's curve. No unit test: it could only repeat the formula. Both probes are under `godot/.godot/probes/` (`ring_falloff.gd`, `ring_render.gd`).

2026-11-23 — Closed (lead). Full `godot/scripts/validate.sh` passed at 4a9246e: 84 suite tests on 4 workers, `trick_trial.gd`, the rig input replay and the main-scene smoke run.
