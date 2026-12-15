# 02: Telltales on the sail

State: open
Status: ready-for-human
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

- [x] Telltales sit on the canopy in sail-rig space and stay with the sail
      through camber flips and a change of sides.
- [ ] They are visible in chase view and in first person.
- [x] Streaming, lifting and drooping are driven by the sim's angle of attack
      and stall flag. Calm air hangs them.
- [x] Their state agrees with the trim bar in issue 01 on the same inputs.
- [x] Only the rider the camera follows carries them, and they feed nothing
      back into physics.
- [x] Reduced motion lowers the flutter.
- [x] The motion runs in a shader with no per-frame allocation.
- [x] `rider_presentation_test` covers construction and the three states.
- [ ] Owner check: the states read from the chase camera at speed.

## Comments

### 2026-12-14: built, ready for the owner check

Commit ad09364 adds the telltales; they show the `SailTrim` state that
7c31744 gave the trim bar ([01](01-trim-bar.md)).

Owner check, in Freeride on a beam reach:

- From the chase camera at planing speed, can you tell flat, lifted and
  drooping apart? Hold S to stall the sail (droop), W to luff it (lift).
- Press V for first person and check both streamers are in view. This box is
  left unticked: a chase capture showed them, and a test checks they are on
  the layer every camera draws, but no first-person frame was rendered.
- Tack and gybe: the streamers should stay on the cloth on both sides.
- Turn on Reduced motion: the flutter should calm while the poses stay.
- Size and colour are a first guess: 46 cm by 5.5 cm, signal yellow, at 1.62 m
  and 2.20 m up the window (`SailTelltales` constants).

What backs the ticked boxes:

- `rider_presentation_test`, on the authored and the fallback rig: no
  telltales until the camera follows the rider, then a child of the canopy
  inside the window; streaming, lifting, drooping and hanging; camber
  following and flipping with the canopy; reduced motion; hiding again; and
  the body's transform and velocity untouched.
- `sail_trim_test`: on every telemetry observation of a ride sheeted hard in
  and then eased right out, the telltales' state equals the published trim
  state, and a rider that does not read local input has none.
- The state comes from `SailTrim.classify`, which reads the sim's stall flag
  and angle of attack. Each frame sets five float shader parameters and
  builds nothing.

"The rider the camera follows" is the rider that reads local input, the same
rule the rider silhouette uses.

