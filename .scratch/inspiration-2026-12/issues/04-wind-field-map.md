# 04: Wind field on the map

State: open
Status: ready-for-human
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

- [x] A grid of arrows covers a stated radius round the rider, player-up like
      the compass. Each arrow points with the sampled wind, and its length
      and brightness follow the sampled speed against the mean.
- [x] Every sample comes from `WindField.sample_at` at sail height, excluding
      the rider's own shadow.
- [x] Sampling runs at a bounded rate and reuses its buffers. The closing
      note states the measured cost.
- [x] Cells in another sail's shadow past `DIRTY_AIR_NOTICE` are tinted
      amber, matching the wind line.
- [x] A test with a fixed field shows an upwind cell reading stronger before
      the rider's own cell does as a gust band approaches.
- [x] Calm air draws no arrows, and high readability applies.
- [x] An online client draws the field it follows from the host.
- [x] The grid draws inside the existing compass disc, behind the board and
      wind arrows, and `hud_layout_test` passes.
- [ ] Owner check: a gust and a rival's shadow can be read and sailed for.

## Later

A larger map with the shoreline, the course gates and a heading line.

## Comments

**2026-12-14, agent.** Built in 9de052f on `feat/inspiration-04-wind-map`.
Every box but the owner check is ticked.

- **The grid.** `WindFieldMap` (`godot/ui/wind_field_map.gd`) samples 49 cells
  10 m apart, covering 40 m round the rider. The grid is player-up: cells stay
  fixed on screen and turn with the heading. Each cell is
  `WindField.sample_at` at the sail's centre of effort (2.05 m up), with the
  rider's own sail (`sim.get_instance_id()`) passed as `exclude_caster`.
  `WindCompass` draws it straight after the backing disc, so the ring, board
  and wind arrows sit on top. Arrow length and brightness run from 0.7× to
  1.4× the mean, which is the regime wind at sail height without gusts,
  turbulence or shadows. Cells at or past the panel's `DIRTY_AIR_NOTICE` draw
  in the wind line's amber `#ffc46b`, always bright. Calm air (mean or cell
  below `CALM_THRESHOLD_MPS`) draws nothing. High readability raises the
  dimmest alpha and thickens the lines.
- **Online.** `main.gd` binds the HUD to the local `WindSurfer`, and the map
  samples `rider.wind_field`. That is the field
  `NetworkGameplayBridge._follow_host_world` feeds through `apply_host_state`
  on a client, and remote riders cast their wakes into it with
  `cast_wind_shadow`. So a client draws the host's gusts, shifts and wakes. I
  confirmed this by reading the code; there is no separate network test.
- **Cost.** `advance()` samples cells in turn, so each grid refreshes 10 times
  a second (490 samples a second) at an even per-frame cost. A long frame
  catches up at most one whole grid. Buffers are allocated once, and sampling
  stops while the field is paused. Measured with `wind_field_map_test` in the
  headless editor (debug) build on an M3 Pro:
  - Clean air: 25 µs per sample, 1.23 ms per grid. That is 12.3 ms per second,
    about 0.21 ms per 60 fps frame.
  - Eight wakes, a full room: 37–54 µs per sample across two runs. That is
    18–27 ms per second, 0.30–0.44 ms per frame.

  Most of each sample is `sample_at` itself. A first draft refreshed 81 cells
  at once, about 3 ms per grid; that is why the grid became 49 cells sampled
  round-robin.
- **Tests.** `wind_field_map_test` (new) covers:
  - the gust band reaching the upwind rim cell about 3 s before the rider's
    cell (fixed standalone field, no turbulence);
  - the rider's cell equalling a direct `sample_at` at sail height;
  - the rider's own wake tinting nothing, while a rival's tints the rider's
    cell and leaves upwind air clean;
  - calm air drawing no arrows;
  - the rate bound and the per-frame cap.

  These also pass: `hud_layout_test`, `presentation_test`, `wind_shift_test`,
  `wind_shadow_test`, `integration_smoke_test`, `multiplayer_hud_test`.

**For the owner check:**

1. Render the map with
   `Godot --path godot --script res://tests/capture_visual.gd -- <out.png> 0 wind-map`.
   It shows a close-hauled rider with a gust 25 m upwind and a rival's wake
   running back beside them.
2. Then sail Freeride in a gusty weather, and online, behind a bot or a second
   copy.
3. Judge whether arrows that are 10 m apart resolve a wake well enough. A
   rival's wake shows as a line of two or three amber arrows. When it runs
   straight through the rider, the amber cell sits under the board, and the
   wind line's DIRTY AIR text carries it.
4. Judge whether the arrows compete with the cyan and magenta wind arrows.
