# 03: Quarter chase view with orbit

State: open
Status: ready-for-human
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

- [x] Quarter is selectable in Settings → View and in the V cycle, and the
      choice persists. Chase stays the default.
- [x] The camera sits on the side the rider stands on. When the rider changes
      sides in a tack, a gybe or when taken aback, it eases across behind the
      board and stays clear of the sail.
- [x] A remappable orbit input swings the camera round the rider in Chase and
      Quarter: a mouse drag, and the controller's right stick horizontal
      axis. The angle holds until the player recentres or changes view.
- [x] Orbit input reaches only the camera. Where weapons are live, firing
      keeps the left mouse button and orbit uses another.
- [x] Planing pullback, field of view, reduced motion, camera shake and the
      above-water clamp behave in Quarter as they do in Chase.
- [x] First person and the recovery camera are unchanged.
- [x] `camera_polish_test` covers the side switch and the held orbit angle.
- [ ] Owner playtest: framing on both tacks, through a gybe and on Big Wave
      Sets.

## Later

Decide after the playtest whether Quarter becomes the default view.

## Comments

### 2026-12-14: built, waiting on the owner playtest

Commit 479cf92 adds the Quarter view and the orbit. The owner playtest is the
one open criterion.

What to look at:

- Press V to step Chase → First Person → Quarter, or pick Quarter in
  Settings → View. Check the rider and the face of the sail on both tacks.
- Tack, gybe and get taken aback in Quarter. The camera should cross behind
  the board to the rider's new side in about 1.3 seconds and stay clear of
  the sail.
- Sail Big Wave Sets in Quarter. The camera sits 2.3 m up, so check whether
  crests hide the rider.
- Orbit in Chase and Quarter: hold the right mouse button and drag, press
  , and . or push the right stick sideways. Recentre with /, the middle mouse
  button or D-pad left. Where weapons are live, check that the left mouse
  button still fires.

Framing numbers to tune after the playtest are the `QUARTER_*` constants in
`godot/player/spring_follow_camera.gd`: 6.4 m back, 2.3 m up, 38° off dead
astern.

Checks behind the ticked boxes, all passing:

- `camera_polish_test`: the V cycle, Quarter's position, the side switch
  passing astern at full distance, the held orbit angle from stick and drag,
  recentring, orbit dropped on a view change and ignored in first person,
  default orbit events pressing no other action, planing pullback, field of
  view, shake and reduced motion in Quarter, and the above-water clamp on a
  real rider.
- `player_profile_test`: the saved view index 2 loads and persists.
- `input_bindings_test`, `input_director_test`, `input_remap_hud_test`: the
  new actions in the catalog, the Controls screen and controller coverage.
- `first_person_test`: first person and its recovery chase are unchanged.

Quarter is view index 2, after First Person, so saved choices keep their
meaning.
