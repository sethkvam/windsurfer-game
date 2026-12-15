# 01: Trim bar with a sweet zone

State: open
Status: ready-for-human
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

- [x] The band's centre is the target trim assistance steers to. One function
      computes it for both the assist and telemetry.
- [x] The marker follows the sheet angle, and the band moves as the apparent
      wind angle changes: bearing away moves it outward.
- [x] The label reads `IN TRIM` inside the band. Outside it, the label names
      the correction with the active device's binding for sail in or sail out.
- [x] The bar shows a neutral state with no band in calm air, in the air,
      through a change of sides and during recovery.
- [x] The band is the same in all three realism modes. On Accessible the
      assist visibly holds the marker inside it.
- [x] High readability and controller prompts apply, and `hud_layout_test`
      passes.
- [x] One focused test checks that the published target matches the assist's
      on a beam reach and on a broad reach.
- [x] The rider sim's behaviour and the network contract are unchanged.
- [ ] Owner check: trim reads at a glance while sailing.

## Comments

### 2026-12-14: built, ready for the owner check

Commit 7c31744 adds the bar; ad09364 adds the telltales that share its
judgement ([02](02-sail-telltales.md)).

Owner check, in Freeride on a beam reach in Balanced:

- Does the SAIL TRIM row read at a glance? Hold S until the marker leaves the
  band on the left (`SAIL OUT · W`), then W until it leaves on the right
  (`SAIL IN · S`), then let go and watch it return to `IN TRIM`.
- Bear away and check the band slides right; switch to Accessible (key 3) and
  check the marker stays inside it.
- Jump, tack and wipe out: the band should disappear each time.
- Is the band wide enough? It is 4 degrees either side of the target, which
  puts its sheeted-in edge on the sim's 19 degree stall angle
  (`SailTrim.BAND_HALF_WIDTH_RAD`).

What backs the ticked boxes:

- `sail_trim_test` (new): the assist's sheet matches
  `RiderSim.trim_target_rad` exactly on all 900 ticks of an Accessible beam
  reach and broad reach, telemetry publishes that target, the broad-reach
  target is further out, the settled sheet sits in the band, the band's edge
  is the sim's stall angle, the four neutral states, and the bar's label,
  band and keyboard and controller prompts.
- Rider sim unchanged: a full-precision trace (`var_to_str` of transform,
  velocity, sheet, sail rotation, heel, angle of attack and events) of 24
  scripted 40 s rides, across the three realism modes, four headings and
  steady or gusty wind, is byte-identical before and after (57,886 lines).
  `rider_sim_test`, `rider_intent_test`, `network_contract_test`,
  `trick_trial.gd` and the rig input replay (no invariant errors) pass.
- `hud_layout_test` and `presentation_test` pass. The panel stays 318 px wide
  with the longest controller prompt.

Two things the owner may want changed:

- The row no longer prints the sheet angle in degrees, in the focused or the
  Instrumented HUD.
- The label names a fault only once the sim's flow agrees, so it trails the
  marker by a fraction of a second while the sail swings to a new sheet angle.

