# 09: Prompts for named moves

State: open
Status: ready-for-agent
Category: enhancement
Created: 2026-12-14
Source: [Inspiration 2026-12](../README.md), Windline's "Press J on a rising wave" prompt

## What to build

In Freeride, when the rider meets a named move's entry conditions, show a
short prompt that names the move and the inputs for it. Each prompt retires
once the player has landed that move.

## Context

Windline shows a prompt in the corner of the view at the moment it applies:
"Press J on a rising wave. Steer in the air, then release."

Windfall has one hint of this kind. `EventToast` shows the light-wind pumping
hint once per session after eight seconds stuck short of the plane
(`godot/ui/hud/event_toast.gd`).

The named moves and their entry thresholds live in `TrickController`
(`NAMED_MOVES`, `LOOP_SPEED_MPS`, `POP_PLANING`, `REACH_DEGREES` and the
rest, `godot/player/trick_controller.gd`). The trick card explains what a
move needed only after the player has done the rotation from the wrong
entry, so a player who never tries a downwind spin never hears of a Vulcan.
The tutorial teaches one basic trick.

A Forward Loop prompt needs to know a ramp or a rising wave face lies ahead.
Ramp positions come from the course's trick lines, and the slope ahead comes
from the shared wave function.

## Acceptance criteria

- [ ] In Freeride, once the tutorial is done, meeting a named move's entry
      conditions shows a prompt naming the move and its inputs, with the
      active device's bindings.
- [ ] The conditions read `TrickController`'s own thresholds.
- [ ] A prompt shows at most once per session. It retires for good once the
      profile records that the player has landed that move.
- [ ] Prompts wait for a clear moment: play phase, on the water, with no
      other toast showing.
- [ ] A Coaching hints setting turns every hint on or off, the pumping hint
      included.
- [ ] A test covers one move's trigger, its once-per-session limit and its
      retirement.
- [ ] Owner check: the prompts arrive in time to act on.

## Comments
