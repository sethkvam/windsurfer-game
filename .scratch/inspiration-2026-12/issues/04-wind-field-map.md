# 04: Wind field on the map

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), the drifting wind arrows on Windline's course map

## What to build

Draw the wind around the rider as a grid of small arrows on the wind and
control map. Gust bands, wind shifts and other sails' wind shadows then show
on the map before they reach the rider.

## Context

Windline's minimap is covered in small wind arrows over depth contours, with
a dotted heading line, a scale bar and a north pointer.

`WindCompass` draws one true-wind arrow and one apparent-wind arrow at the
rider (`godot/ui/wind_compass.gd`). The wind line beneath names dirty air
once the rider is already in it (`godot/ui/hud/wind_control_panel.gd`).

Windfall has a real spatial field to draw. `WindField.sample_at(position,
time, exclude_caster)` is the single wind authority and includes the
travelling gust band, gust veer, turbulence and wind shadows;
`shadow_deficit_at` gives the wake deficit at a point
(`godot/physics/wind_field.gd`). The compass is player-up, and calm air draws
no arrows.

## Acceptance criteria

- [ ] A grid of arrows covers a stated radius round the rider, player-up like
      the compass. Each arrow points with the sampled wind, and its length
      and brightness follow the sampled speed against the mean.
- [ ] Every sample comes from `WindField.sample_at` at sail height, excluding
      the rider's own shadow.
- [ ] Sampling runs at a bounded rate and reuses its buffers. The closing
      note states the measured cost.
- [ ] Cells in another sail's shadow past `DIRTY_AIR_NOTICE` are tinted
      amber, matching the wind line.
- [ ] A test with a fixed field shows an upwind cell reading stronger before
      the rider's own cell does as a gust band approaches.
- [ ] Calm air draws no arrows, and high readability applies.
- [ ] An online client draws the field it follows from the host.
- [ ] The grid draws inside the existing compass disc, behind the board and
      wind arrows, and `hud_layout_test` passes.
- [ ] Owner check: a gust and a rival's shadow can be read and sailed for.

## Later

A larger map with the shoreline, the course gates and a heading line.

## Comments
