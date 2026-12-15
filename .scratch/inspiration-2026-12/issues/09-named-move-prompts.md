# 09: Prompts for named moves

State: open
Status: ready-for-human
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

- [x] In Freeride, once the tutorial is done, meeting a named move's entry
      conditions shows a prompt naming the move and its inputs, with the
      active device's bindings.
- [x] The conditions read `TrickController`'s own thresholds.
- [x] A prompt shows at most once per session. It retires for good once the
      profile records that the player has landed that move.
- [x] Prompts wait for a clear moment: play phase, on the water, with no
      other toast showing.
- [x] A Coaching hints setting turns every hint on or off, the pumping hint
      included.
- [x] A test covers one move's trigger, its once-per-session limit and its
      retirement.
- [ ] Owner check: the prompts arrive in time to act on.

## Comments

2026-12-14: Implemented in aa81f11. `EventToast` prompts each named move
through the new `MoveCoach` (`godot/ui/move_coach.gd`). Its entry check is the
static `TrickController.entry_met`, the same rule a landing is scored by. The
loops and Table Top also need a kicker ahead: a course ramp (`course_ramp`
group) within 0.8–2.6 s of travel, or a rising face from
`WaveSurface.sample_at`. Prompts run only in Freeride's play phase after the
first ride, with the rider on the water and not turning or grinding, and only
once no other toast is showing. Each move prompts once per session, with at
least 15 s between prompts. A move retires once the profile's new
`records.landed_moves` holds it; older profiles load with none landed. The
Double Forward Loop and Spock wait until the Forward Loop and Vulcan are
landed. The Coaching hints setting (Settings, on by default) also silences the
pumping hint. `move_coach_test` covers the Forward Loop's trigger, its
once-per-session limit, its retirement through a saved profile, the
clear-moment gate and the setting. trick_system_test, player_profile_test,
profile_director_test, hud_layout_test, presentation_test and
integration_smoke_test still pass.

For the owner check, sail Freeride at speed toward the West or South launch
ramp, or up a Rolling Swell face. Do the prompts arrive in time to act on? A
prompt needs its entry held for 0.4 s and stays up 4 s. Also check that the
Backloop prompt, whose entry is only 6 m/s, does not come too early or too
often. Tuning lives in `MoveCoach`'s constants.
