# 10: Activity control strip

State: open
Status: ready-for-agent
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

- [ ] A strip lists the actions live in the current activity and phase:
      sailing actions everywhere, trick actions where the activity is
      `freestyle`, weapon actions where weapons are live.
- [ ] Labels come from `InputBindings` for the last-used device and update on
      a remap or a device change.
- [ ] The strip fades once each listed action has been used, or after a set
      time, and returns after a pause or a device change.
- [ ] A setting chooses always shown, fading or hidden.
- [ ] It keeps clear of the other panels at the smallest supported window and
      with high readability, and `hud_layout_test` passes.
- [ ] The wind and control map keeps its five keys.
- [ ] Owner check: a first look at Freeride reads as a handful of controls.

## Comments
