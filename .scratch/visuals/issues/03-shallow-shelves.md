# 03: Shallow shelves (Visuals 24)

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-13
Source: owner's visuals list, item 24

## What to build

Add a visible sandy shelf and caustics where big swells calm near land.
[Playtest 02 §4](../../playtests/issues/02-big-wave-sets-session.md) asks
whether that calming reads as shallow water or as waves vanishing.

## Acceptance criteria

- [x] A sand shelf lies under each island's shoaling ring and the reef's.
- [x] The sea turns sandy turquoise over the shelves and throws caustics.
- [x] Shelves are visual only and sit below the deepest Rolling Swell trough,
      so they never collide, poke through or ring themselves with shore foam.
- [ ] Owner playtest: the calm now reads as shallow water (playtest 02 §4 and
      playtest 03 §3).

## Later

Tide Garden.

## Comments

### 2026-10-13 — implementation (Claude)

- `WorldBuilder._build_shelves` adds depth-only sand rings: from 0.8× each
  island's radius at −2.2 m out to the end of its shoaling ring at −5.9 m, and
  a reef ring rising from 120 m to beyond the boundary rocks. They carry no
  collision and `StyleDirector` skips them.
- The ocean reconstructs the floor under each pixel from the depth texture;
  within ~5.6 m of the surface it blends toward a sand tint from the art
  style's land colour and adds a drifting caustic web (two crossed Worley edge
  layers, bent by wave slope). Caustics need direct sun: cloud, rain and a sun
  below ~20° dim them, and reduced motion slows them. The web is computed only
  over shelves.
- Verified: `world_structure_test` (one shelf per island plus the reef, all
  below −2 m and visual-only), `graphics_fx_test`, captures at midday (Coastal
  Ink) and golden hour (Natural Realism).
