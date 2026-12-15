# 06: Tall backdrop and a named arena

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's mountain backdrop and place title

## What to build

Give the arena high relief on the horizon, well beyond the boundary reef, and
give it an original name and place line. Together they give the water scale,
depth and an identity.

## Context

Windline's view is framed by mountains that rise to about a third of the
frame, with a palm shoreline at their foot and a place title in the HUD.

Windfall's arena is 350 m of water with four islands between 3.8 m and 5.8 m
high, a boundary reef and a landmark tower (`GameConfig.ISLANDS`,
`godot/world/world_builder.gd`). The sky shader hazes the horizon
(`godot/world/sky_material.gd`). From the chase camera most headings show a
flat horizon.

The islands come from `assets/models/islands.glb` with a procedural fallback,
and each art direction styles its own surfaces. The backdrop needs a look in
Coastal Ink, Natural Realism and Stormglass, which is the owner's call.

## Acceptance criteria

- [ ] Distant high relief stands beyond the boundary reef across enough of
      the horizon that most headings have it in view.
- [ ] It has no collision and leaves wind, waves, courses and the play area
      unchanged.
- [ ] Each of the three art directions styles it. Time of day lights it and
      weather hazes it.
- [ ] It is static geometry in a few draw calls. The closing note states the
      frame cost on the Performance tier.
- [ ] It ships as a checked-in Blender source and GLB with a procedural
      fallback, following `tools/blender/README.md`.
- [ ] The arena has an original name and place line, shown on the activity
      selector and at the start of a session.
- [ ] Owner check: the look in each art direction.

## Later

More venues, each with its own prevailing wind and sea.

## Comments
