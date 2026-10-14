# 04: Rain, spray and glitter (Visuals 25)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 25

## What to build

Draw rain streaks in squalls, spray specks and sun glitter with cheap shader
scatter instead of particles on the Low preset.

## Acceptance criteria

- [x] Sun glitter flashes on the sun's reflection path, dimmed by cloud and
      rain, without shimmering at the horizon.
- [x] On Performance, rain falls as one shader-scattered mesh instead of
      particles, slanted by the wind and anchored in world space.
- [x] On Performance, board spray is shader-scattered specks instead of
      particles.
- [x] Balanced and High keep their particles.
- [ ] Owner playtest: squall rain and spray on Performance read as well as
      the particles, and glitter does not strobe (playtest 03 §4).

## Later

Xor's "Efficient Chaos" and "Turbulence".

## Comments

### 2026-10-13 — implementation (Claude)

- Glitter is an ocean-shader term: ~30 cm cells flash briefly with a
  pin-point and a short four-way flare where the normal is near the sun's
  half vector. Cells under a pixel fade out. `StyleDirector` scales it with
  sunlight and precipitation; reduced motion slows the flashes to a quarter.
- `world/shader_scatter.gd` builds static meshes of seeded quads whose vertex
  shaders move every quad: 700 rain streaks wrapping a 30×18×30 m box around
  the camera, and 64 spray specks on ballistic arcs off the rail, culled once
  they fall back to the water. `WeatherPresentation` and `BoardVFX` switch to
  them on Performance.
- Verified: `weather_presentation_test` (Performance draws scattered streaks,
  the others particles), `graphics_fx_test`, captures of glitter at golden
  hour, a Performance squall, and Performance spray.
