# 02: Telltales on the sail

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), two yellow streamers on Windline's sail

## What to build

Put telltales on the local rider's sail canopy. They stream flat when flow is
attached, lift and flutter when the sail luffs, and droop when it stalls.

## Context

The recording shows two streamers on the sail, flat for the whole time the
HUD read "IN TRIM". How they behave when stalled was not seen; the three
states here follow how real telltales read.

Windfall's sail cues today are the masthead windsock, which shows apparent
wind direction and strength (`godot/player/mast_windsock.gd`), and the canopy
shader, which shows pressure, gust and sheet tension
(`godot/player/sail_surface_material.gd`). Neither says whether the trim is
right.

`SailingDynamics.StepOutput` already has `angle_of_attack_rad` and `stalled`,
and the step blends toward a luffing force as the sail is eased
(`godot/physics/sailing_dynamics.gd`). The canopy's lower panel is a clear
window, so a telltale on the far side reads through it.
`RiderPresentation` builds the sail mesh and the windsock
(`_make_sail_mesh`, `_attach_sail_surface`, `_build_mast_windsock`).

This is the on-sail partner of [01: Trim bar](01-trim-bar.md).

## Acceptance criteria

- [ ] Telltales sit on the canopy in sail-rig space and stay with the sail
      through camber flips and a change of sides.
- [ ] They are visible in chase view and in first person.
- [ ] Streaming, lifting and drooping are driven by the sim's angle of attack
      and stall flag. Calm air hangs them.
- [ ] Their state agrees with the trim bar in issue 01 on the same inputs.
- [ ] Only the rider the camera follows carries them, and they feed nothing
      back into physics.
- [ ] Reduced motion lowers the flutter.
- [ ] The motion runs in a shader with no per-frame allocation.
- [ ] `rider_presentation_test` covers construction and the three states.
- [ ] Owner check: the states read from the chase camera at speed.

## Comments
