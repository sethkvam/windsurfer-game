# 08: Freeride session summary

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's distance and session-time readout

## What to build

Track a Freeride session the way a GPS watch does: distance sailed, top
speed, longest unbroken time on the plane and session time. Show them when
the session ends and keep the bests in the profile.

## Context

Windline keeps distance and session time on screen throughout free ride.

A Freeride session ends with the line "Freeride session complete."
(`ActivityController.finish_local`, `godot/ui/activity_controller.gd`). The
profile's only Freeride record is `freestyle_high_score`
(`godot/core/player_profile.gd`), so a session spent sailing fast with no
tricks leaves nothing behind.

Telemetry already carries `speed_mps`, `planing_factor`, `airborne` and
`wiped_out`. The profile is schema v1 with atomic replacement, and older
files must keep loading.

## Acceptance criteria

- [ ] A session tracks distance sailed, top speed, longest unbroken time on
      the plane and session time.
- [ ] Paused time, recovery and the jump made by the R reset are left out of
      every figure.
- [ ] The Freeride results screen shows all four, with speed in knots and
      distance in kilometres.
- [ ] The profile keeps the best top speed and the longest plane. A new best
      is called out in the results, and the progress screen lists both.
- [ ] A profile saved before these records existed loads with them at zero.
- [ ] The focused HUD shows a compact distance and session-time line during
      Freeride.
- [ ] A test feeds scripted telemetry through a pause, a wipeout and a reset
      and checks the four figures.

## Comments
