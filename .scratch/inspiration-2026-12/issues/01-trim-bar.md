# 01: Trim bar with a sweet zone

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's trim bar and "IN TRIM" label

## What to build

Show sail trim in the focused HUD as a horizontal bar. A marker shows the
current sheet angle and a highlighted band shows the sheet angles that keep
flow attached in the current apparent wind. A label beside it reads `IN TRIM`
inside the band; outside it, the label names the correction and the key that
makes it.

## Context

The focused HUD prints trim as text, `SAIL TRIM  N deg`
(`godot/ui/hud/sailing_telemetry_panel.gd`). A sheet angle in degrees says
nothing about whether it is the right angle for the wind the rider is in.

Telemetry already carries `sail_trim` (0 to 1 across the sheet range),
`sail_trim_degrees`, `angle_of_attack_degrees` and `stalled`
(`godot/player/wind_surfer.gd`). Trim assistance steers toward the apparent
wind angle off the bow minus 15 degrees (`RiderSim._update_sail_trim`), and
that target is not published.

The same panel draws the foil's ride height as a bar that turns amber near
the breach line (`_show_ride_height`), which is a pattern to reuse.

## Acceptance criteria

- [ ] The band's centre is the target trim assistance steers to. One function
      computes it for both the assist and telemetry.
- [ ] The marker follows the sheet angle, and the band moves as the apparent
      wind angle changes: bearing away moves it outward.
- [ ] The label reads `IN TRIM` inside the band. Outside it, the label names
      the correction with the active device's binding for sail in or sail out.
- [ ] The bar shows a neutral state with no band in calm air, in the air,
      through a change of sides and during recovery.
- [ ] The band is the same in all three realism modes. On Accessible the
      assist visibly holds the marker inside it.
- [ ] High readability and controller prompts apply, and `hud_layout_test`
      passes.
- [ ] One focused test checks that the published target matches the assist's
      on a beam reach and on a broad reach.
- [ ] The rider sim's behaviour and the network contract are unchanged.
- [ ] Owner check: trim reads at a glance while sailing.

## Comments
