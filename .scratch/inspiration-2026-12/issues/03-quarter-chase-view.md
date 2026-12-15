# 03: Quarter chase view with orbit

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's camera framing and "Drag: Orbit" control

## What to build

Add a third camera view, **Quarter**. It sits lower and closer than Chase, on
the rider's windward aft quarter, so the rider and the face of the sail fill
the frame. Add an orbit input that swings the chase camera round the rider
and leaves it where the player put it.

## Context

Windline's camera looks from behind and to windward: the rider is nearest the
camera, the sail stands beyond them, and both fill about half the frame
height. Over 16 seconds the angle held steady with a level horizon.

Chase follows 10.5 m behind along the direction of travel and 4.6 m up, with
a 5.5 m look-ahead (`godot/player/spring_follow_camera.gd`). From dead astern
the sail is close to edge-on and the rider is small.

`GameSettings.CAMERA_NAMES` is `["Chase", "First Person"]`, and V cycles it.
Photo mode already orbits by mouse drag and by the steering and sail axes
(`godot/ui/photo_mode.gd`), but it pauses the game. Left mouse fires a weapon
where weapons are live. On a controller the right stick's vertical axis is
the sail and its horizontal axis is free.

Planing pullback, the speed field of view, banking, impact shake, reduced
motion and the above-water clamp all live in the chase update and apply to
the new view.

## Acceptance criteria

- [ ] Quarter is selectable in Settings → View and in the V cycle, and the
      choice persists. Chase stays the default.
- [ ] The camera sits on the side the rider stands on. When the rider changes
      sides in a tack, a gybe or when taken aback, it eases across behind the
      board and stays clear of the sail.
- [ ] A remappable orbit input swings the camera round the rider in Chase and
      Quarter: a mouse drag, and the controller's right stick horizontal
      axis. The angle holds until the player recentres or changes view.
- [ ] Orbit input reaches only the camera. Where weapons are live, firing
      keeps the left mouse button and orbit uses another.
- [ ] Planing pullback, field of view, reduced motion, camera shake and the
      above-water clamp behave in Quarter as they do in Chase.
- [ ] First person and the recovery camera are unchanged.
- [ ] `camera_polish_test` covers the side switch and the held orbit angle.
- [ ] Owner playtest: framing on both tacks, through a gybe and on Big Wave
      Sets.

## Later

Decide after the playtest whether Quarter becomes the default view.

## Comments
