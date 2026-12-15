# 10: Activity control strip

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's five-action control strip

## What to build

Show a compact strip of the controls that are live in the current activity,
labelled for the device in use. It fades once the player has used them.

## Context

Windline lists its five actions along the bottom of the view at all times.

Windfall binds about twenty actions (`godot/README.md`, Controls). The wind
and control map shows five of them, lit while held: sail out, sail in, steer
left, steer right and the view toggle
(`godot/ui/hud/wind_control_panel.gd`). Pump, jump, the grabs, boost, the
signature move and the weapon actions appear only in the tutorial and on the
Controls screen. After the tutorial a player has no reminder of them, and no
cue for which ones apply in the activity they chose.

`InputBindings.primary_prompt` and `prompt_snapshot` give the live label for
any action and device (`godot/core/input_bindings.gd`). The activity
catalogue declares each activity's capabilities, such as `freestyle` and its
match mode (`godot/gameplay/activity_catalog.gd`).

## Acceptance criteria

- [x] A strip lists the actions live in the current activity and phase:
      sailing actions everywhere, trick actions where the activity is
      `freestyle`, weapon actions where weapons are live.
- [x] Labels come from `InputBindings` for the last-used device and update on
      a remap or a device change.
- [x] The strip fades once each listed action has been used, or after a set
      time, and returns after a pause or a device change.
- [x] A setting chooses always shown, fading or hidden.
- [x] It keeps clear of the other panels at the smallest supported window and
      with high readability, and `hud_layout_test` passes.
- [x] The wind and control map keeps its five keys.
- [ ] Owner check: a first look at Freeride reads as a handful of controls.

## Comments

2026-12-14: Implemented in 970dfd9 (`godot/ui/hud/control_strip.gd`). The
strip sits bottom-centre and lists what the wind and control map does not
already show, so the two never repeat a key: pump, jump and boost everywhere;
grab (left / right as one pair) and signature where the activity is
`freestyle`; fire, reload and weapon while weapons are live. Weapon liveness
is the rider's existing `combat_live` flag, which `LocalInputSource` sets
from the room's phase and which now also travels in telemetry. So in Gale
Run the weapons join once the room's own countdown ends. The strip is hidden
on the Warboard, outside countdown and play, and beside the first-ride card,
which teaches these controls itself. Settings → Control strip offers Fading
(the default), Always shown and Hidden, saved in the profile. Fading dims
each control once used and fades the strip when all are used or after 25 s
of play. It returns after a pause, a device change, a new attempt or newly
live controls. To add a control later (say issue 03's camera orbit), add a
row to `CONTROLS`.

Backing tests: `control_strip_test` (lists per activity and phase, device and
remap labels, fade on use and on time, return after a pause and a device
change, Always shown and Hidden, the map's five keys). `hud_layout_test` now
runs at 1280x800 with high readability and adds Freeride play and Gale Run
with live weapons. `player_profile_test` covers clamping the new setting.

Owner check: start plain Freeride (not the first ride) and judge whether the
five chips (`P PUMP`, `SPACE JUMP`, `SHIFT BOOST`, `Q / E GRAB`,
`F SIGNATURE`) read as a handful of controls. Also look at whether 25 s
fades too fast or too slow.
